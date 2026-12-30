// Package config builds the sing-box config the app runs.
package config

import (
	"encoding/json"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"ferrywren/core/preset"
)

type Object = map[string]any

type Request struct {
	Nodes       []string        `json:"nodes"` // sing-box outbounds as JSON
	Selected    string          `json:"selected"`
	Region      string          `json:"region"`
	Toggles     map[string]bool `json:"toggles"`
	DataDir     string          `json:"dataDir"`
	APIPort     int             `json:"apiPort"`
	Secret      string          `json:"secret"`
	ProxyPort   int             `json:"proxyPort"` // 0: no inbound, used for latency tests
	SystemProxy bool            `json:"systemProxy"`

	// Custom rules are checked before the country preset.
	Custom    []CustomRule `json:"custom"`
	AllowLAN  bool         `json:"allowLAN"`
	DirectDNS string       `json:"directDNS"` // "", an IP (UDP) or an https:// URL
	IPv4Only  bool         `json:"ipv4Only"`
	Fragment  bool         `json:"fragment"`  // split the TLS handshake
	Multiplex string       `json:"multiplex"` // "", smux, yamux or h2mux
	LogLevel  string       `json:"logLevel"`
	// TUN captures the whole machine's traffic; the core then needs root.
	TUN bool `json:"tun"`
}

type CustomRule struct {
	Kind     string   `json:"kind"` // domain_suffix, domain_keyword, ip_cidr, process_name or list
	Values   []string `json:"values"`
	Outbound string   `json:"outbound"` // proxy, direct or block
}

// custom turns the user's rules into route rules plus the rule sets they name.
func custom(rules []CustomRule, rulesDir string, have map[string]bool) (out, sets []Object, err error) {
	for _, r := range rules {
		if len(r.Values) == 0 {
			continue
		}
		rule := Object{}
		switch r.Outbound {
		case "block":
			rule["action"] = "reject"
		case "proxy", "direct":
			rule["outbound"] = r.Outbound
		default:
			return nil, nil, fmt.Errorf("custom rule: unknown outbound %q", r.Outbound)
		}
		switch r.Kind {
		case "domain_suffix", "domain_keyword", "ip_cidr", "process_name":
			rule[r.Kind] = r.Values
		case "list":
			for _, tag := range r.Values {
				kind, name, _ := strings.Cut(tag, ":")
				path := filepath.Join(rulesDir, filepath.Base(kind), filepath.Base(name)+".srs")
				if _, err := os.Stat(path); err != nil {
					return nil, nil, fmt.Errorf("custom rule: no list named %q", tag)
				}
				if !have[tag] {
					have[tag] = true
					sets = append(sets, Object{"type": "local", "tag": tag, "format": "binary", "path": path})
				}
			}
			rule["rule_set"] = r.Values
		default:
			return nil, nil, fmt.Errorf("custom rule: unknown kind %q", r.Kind)
		}
		out = append(out, rule)
	}
	return out, sets, nil
}

// dnsRules mirrors the domain matching of the route rules, so that a name is
// looked up the same way its connection will travel. Order is kept: a proxied
// rule that comes first must win over a later direct one.
func dnsRules(route []preset.Object, directServer string) []Object {
	out := []Object{}
	for _, r := range route {
		var server string
		switch r["outbound"] {
		case "direct":
			server = directServer
		case "proxy":
			server = "remote"
		default:
			continue
		}
		match := Object{}
		for _, k := range []string{"domain_suffix", "domain_keyword", "process_name"} {
			if v, ok := r[k]; ok {
				match[k] = v
			}
		}
		if tags, ok := r["rule_set"].([]string); ok {
			// Only domain lists can be matched before there is an address.
			var domains []string
			for _, t := range tags {
				if strings.HasPrefix(t, "geosite:") {
					domains = append(domains, t)
				}
			}
			if len(domains) > 0 {
				match["rule_set"] = domains
			}
		}
		if len(match) > 0 {
			match["server"] = server
			out = append(out, match)
		}
	}
	return out
}

// tune applies the TLS and multiplex options to the servers that can take them.
func tune(o Object, r Request) {
	kind, _ := o["type"].(string)
	switch kind {
	case "vless", "vmess", "trojan", "anytls", "http":
		if t, ok := o["tls"].(map[string]any); ok && r.Fragment {
			t["record_fragment"] = true
		}
	}
	switch kind {
	case "vless", "vmess", "trojan", "shadowsocks":
		if flow, _ := o["flow"].(string); r.Multiplex != "" && flow == "" {
			o["multiplex"] = Object{"enabled": true, "protocol": r.Multiplex}
		}
	}
}

func Build(r Request) (Object, error) {
	if len(r.Nodes) == 0 {
		return nil, fmt.Errorf("no servers")
	}
	var outbounds []Object
	var tags []string
	for _, n := range r.Nodes {
		var o Object
		if err := json.Unmarshal([]byte(n), &o); err != nil {
			return nil, err
		}
		tune(o, r)
		tag, _ := o["tag"].(string)
		tags = append(tags, tag)
		outbounds = append(outbounds, o)
	}
	selector := Object{"type": "selector", "tag": "proxy", "outbounds": tags, "interrupt_exist_connections": true}
	for _, t := range tags {
		if t == r.Selected {
			selector["default"] = t
		}
	}
	outbounds = append(outbounds, selector, Object{"type": "direct", "tag": "direct"})

	file := filepath.Join(r.DataDir, "preset", filepath.Base(r.Region)+".json")
	data, err := os.ReadFile(file)
	if err != nil {
		data, err = os.ReadFile(filepath.Join(r.DataDir, "preset", "default.json"))
	}
	if err != nil {
		return nil, err
	}
	route, _, err := preset.Route(data, filepath.Join(r.DataDir, "rules"), r.Toggles)
	if err != nil {
		return nil, err
	}
	sets := route["rule_set"].([]preset.Object)
	have := map[string]bool{}
	for _, s := range sets {
		have[s["tag"].(string)] = true
	}
	mine, extra, err := custom(r.Custom, filepath.Join(r.DataDir, "rules"), have)
	if err != nil {
		return nil, err
	}
	head := append([]preset.Object{{"action": "sniff"}}, mine...)
	head = append(head, preset.Object{"ip_is_private": true, "outbound": "direct"})
	route["rules"] = append(head, route["rules"].([]preset.Object)...)
	route["rule_set"] = append(sets, extra...)
	route["auto_detect_interface"] = true
	dns := Object{"type": "local", "tag": "local"}
	servers := []Object{dns}
	resolver := Object{"server": "local"}
	if d := strings.TrimSpace(r.DirectDNS); d != "" {
		server := Object{"type": "udp", "tag": "direct-dns", "server": d}
		if u, err := url.Parse(d); err == nil && u.Scheme == "https" && u.Host != "" {
			// The DNS server's own name is looked up by the system.
			server = Object{"type": "https", "tag": "direct-dns", "server": u.Hostname(), "domain_resolver": "local"}
			if u.Path != "" {
				server["path"] = u.Path
			}
		}
		servers = append(servers, server)
		resolver["server"] = "direct-dns"
	}
	if r.IPv4Only {
		resolver["strategy"] = "ipv4_only"
	}
	route["default_domain_resolver"] = resolver

	inbounds := []Object{}
	listen := "127.0.0.1"
	if r.AllowLAN {
		listen = "0.0.0.0"
	}
	tun := r.TUN && r.ProxyPort > 0 // the latency tester never takes over the network
	if r.ProxyPort > 0 {
		inbounds = append(inbounds, Object{
			"type": "mixed", "tag": "mixed", "listen": listen,
			"listen_port": r.ProxyPort, "set_system_proxy": r.SystemProxy && !tun,
		})
	}
	dnsConfig := Object{"servers": servers}
	if tun {
		inbounds = append(inbounds, Object{
			"type": "tun", "tag": "tun", "address": []string{"172.19.0.1/30", "fdfe:dcba:9876::1/126"},
			"auto_route": true, "strict_route": true, "stack": "mixed",
		})
		// Apps' DNS queries are answered by us: names that go direct are
		// resolved locally, everything else through the server.
		dnsConfig["servers"] = append(servers, Object{"type": "https", "tag": "remote", "server": "1.1.1.1", "detour": "proxy"})
		dnsConfig["rules"] = dnsRules(route["rules"].([]preset.Object), resolver["server"].(string))
		dnsConfig["final"] = "remote"
		if r.IPv4Only {
			dnsConfig["strategy"] = "ipv4_only"
		}
		rules := route["rules"].([]preset.Object)
		route["rules"] = append([]preset.Object{rules[0], {"protocol": "dns", "action": "hijack-dns"}}, rules[1:]...)
	}
	level := r.LogLevel
	if level == "" {
		level = "info"
	}
	return Object{
		"log":       Object{"level": level, "timestamp": true},
		"dns":       dnsConfig,
		"inbounds":  inbounds,
		"outbounds": outbounds,
		"route":     route,
		"experimental": Object{"clash_api": Object{
			"external_controller": fmt.Sprintf("127.0.0.1:%d", r.APIPort), "secret": r.Secret,
		}},
	}, nil
}
