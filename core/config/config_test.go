package config

import (
	"encoding/base64"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"ferrywren/core/sub"
)

const uuid = "11111111-2222-3333-4444-555555555555"

// Every supported link type must parse and be accepted by sing-box.
func TestLinksMakeValidConfig(t *testing.T) {
	vmess := base64.StdEncoding.EncodeToString([]byte(`{"ps":"vm","add":"example.com","port":443,"id":"` + uuid + `","aid":"0","net":"ws","path":"/a?ed=2048","host":"h.example.com","tls":"tls"}`))
	links := []string{
		"vless://" + uuid + "@example.com:443?security=reality&pbk=jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0&sid=ab&sni=a.com&flow=xtls-rprx-vision#My server",
		"vless://" + uuid + "@example.com:443?security=tls&type=grpc&serviceName=s#same",
		"trojan://pw@example.com:443?type=httpupgrade&path=/x#same",
		"vmess://" + vmess,
		"ss://" + base64.RawURLEncoding.EncodeToString([]byte("aes-256-gcm:pw")) + "@1.2.3.4:8388#ss",
		"ss://" + base64.StdEncoding.EncodeToString([]byte("aes-256-gcm:p@ss@1.2.3.4:8388")) + "#legacy",
		"hysteria2://pw@example.com:443?obfs=salamander&obfs-password=o&insecure=1#hy",
		"tuic://" + uuid + ":pw@example.com:443?congestion_control=bbr&alpn=h3#tuic",
		"unknown://nope",
	}
	body := base64.StdEncoding.EncodeToString([]byte(strings.Join(links, "\n")))
	nodes, skipped := sub.Parse(body)
	if len(nodes) != 8 || skipped != 1 {
		t.Fatalf("nodes=%d skipped=%d", len(nodes), skipped)
	}
	if nodes[0].Tag != "My server" || nodes[2].Tag != "same 2" {
		t.Fatalf("tags: %q %q", nodes[0].Tag, nodes[2].Tag)
	}
	var configs []string
	for _, n := range nodes {
		configs = append(configs, n.Config)
	}
	data, _ := filepath.Abs("../data")
	bin, _ := filepath.Abs("../bin/sing-box")
	if _, err := os.Stat(bin); err != nil {
		t.Skip("core/bin/sing-box not built")
	}
	for _, region := range []string{"ir", "cn", "ru", "default"} {
		cfg, err := Build(Request{Nodes: configs, Selected: "same", Region: region, DataDir: data, APIPort: 9999, Secret: "s", ProxyPort: 9998})
		if err != nil {
			t.Fatal(err)
		}
		out, _ := json.Marshal(cfg)
		path := filepath.Join(t.TempDir(), "c.json")
		os.WriteFile(path, out, 0o600)
		if msg, err := exec.Command(bin, "check", "-c", path).CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s", region, err, msg)
		}
	}
}

// Every custom rule kind and advanced option must be accepted by sing-box, and
// custom rules must come before the preset's.
func TestCustomRulesAndOptions(t *testing.T) {
	data, _ := filepath.Abs("../data")
	bin, _ := filepath.Abs("../bin/sing-box")
	if _, err := os.Stat(bin); err != nil {
		t.Skip("core/bin/sing-box not built")
	}
	nodes := []string{
		`{"type":"vless","tag":"a","server":"example.com","server_port":443,"uuid":"` + uuid + `","tls":{"enabled":true}}`,
		`{"type":"trojan","tag":"b","server":"example.com","server_port":443,"password":"p","tls":{"enabled":true}}`,
	}
	for _, dns := range []string{"", "8.8.8.8", "https://dns.google/dns-query"} {
		cfg, err := Build(Request{
			Nodes: nodes, Region: "ir", DataDir: data, APIPort: 9999, Secret: "s", ProxyPort: 9998,
			AllowLAN: true, DirectDNS: dns, IPv4Only: true, Fragment: true, Multiplex: "h2mux", LogLevel: "warn",
			Custom: []CustomRule{
				{Kind: "domain_suffix", Values: []string{"example.org"}, Outbound: "direct"},
				{Kind: "domain_keyword", Values: []string{"ads"}, Outbound: "block"},
				{Kind: "ip_cidr", Values: []string{"1.1.1.1", "10.0.0.0/8", "2001:db8::/32"}, Outbound: "proxy"},
				{Kind: "process_name", Values: []string{"Telegram"}, Outbound: "proxy"},
				{Kind: "list", Values: []string{"geosite:instagram", "geoip:ir"}, Outbound: "proxy"},
			},
		})
		if err != nil {
			t.Fatal(err)
		}
		out, _ := json.Marshal(cfg)
		var built struct {
			Route struct{ Rules []map[string]any }
		}
		json.Unmarshal(out, &built)
		if built.Route.Rules[1]["domain_suffix"] == nil {
			t.Fatalf("custom rule is not first: %v", built.Route.Rules[1])
		}
		path := filepath.Join(t.TempDir(), "c.json")
		os.WriteFile(path, out, 0o600)
		if msg, err := exec.Command(bin, "check", "-c", path).CombinedOutput(); err != nil {
			t.Fatalf("dns %q: %v\n%s", dns, err, msg)
		}
	}
	if _, err := Build(Request{Nodes: nodes, Region: "ir", DataDir: data, Custom: []CustomRule{{Kind: "list", Values: []string{"geosite:no-such"}, Outbound: "proxy"}}}); err == nil {
		t.Fatal("unknown list accepted")
	}
}

func TestTUN(t *testing.T) {
	data, _ := filepath.Abs("../data")
	bin, _ := filepath.Abs("../bin/sing-box")
	nodes := []string{`{"type":"socks","tag":"a","server":"127.0.0.1","server_port":1}`}
	for _, region := range []string{"ir", "cn", "ru", "default"} {
		r := Request{Nodes: nodes, Region: region, DataDir: data, APIPort: 9999, ProxyPort: 9998, SystemProxy: true, TUN: true,
			Custom: []CustomRule{{Kind: "domain_suffix", Values: []string{"snapp.ir"}, Outbound: "direct"}}}
		cfg, err := Build(r)
		if err != nil {
			t.Fatal(err)
		}
		out, _ := json.Marshal(cfg)
		for _, want := range []string{`"type":"tun"`, `"action":"hijack-dns"`, `"set_system_proxy":false`, `"domain_suffix":["snapp.ir"],"server":"local"`} {
			if !strings.Contains(string(out), want) {
				t.Fatalf("%s: missing %s", region, want)
			}
		}
		if _, err := os.Stat(bin); err != nil {
			continue
		}
		path := filepath.Join(t.TempDir(), "c.json")
		os.WriteFile(path, out, 0o600)
		if msg, err := exec.Command(bin, "check", "-c", path).CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s", region, err, msg)
		}
		// The tester must never take over the network.
		r.ProxyPort = 0
		cfg, _ = Build(r)
		if out, _ := json.Marshal(cfg); strings.Contains(string(out), `"type":"tun"`) {
			t.Fatal("tester config has a tun inbound")
		}
	}
}
