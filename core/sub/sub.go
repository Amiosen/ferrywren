// Package sub turns subscription content into sing-box outbounds.
package sub

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net"
	"net/url"
	"strconv"
	"strings"
)

type Object = map[string]any

type Node struct {
	Tag    string `json:"tag"`
	Type   string `json:"type"`
	Server string `json:"server"`
	Config string `json:"config"` // sing-box outbound as JSON
}

// Parse accepts a sing-box config, a list of share links, or that list in
// base64. It returns the usable nodes and the number of entries skipped.
// ponytail: no Clash YAML yet; add it when a subscription only serves that.
func Parse(content string) (nodes []Node, skipped int) {
	content = strings.TrimSpace(content)
	var outbounds []Object
	if strings.HasPrefix(content, "{") {
		var cfg struct{ Outbounds []Object }
		if json.Unmarshal([]byte(content), &cfg) != nil {
			return nil, 1
		}
		for _, o := range cfg.Outbounds {
			switch o["type"] {
			case "direct", "block", "dns", "selector", "urltest", nil:
			default:
				delete(o, "detour")
				delete(o, "domain_resolver")
				outbounds = append(outbounds, o)
			}
		}
	} else {
		if decoded, ok := b64(content); ok && strings.Contains(decoded, "://") {
			content = decoded
		}
		for _, line := range strings.Fields(strings.ReplaceAll(content, " ", "%20")) {
			o, err := link(line)
			if err != nil {
				skipped++
				continue
			}
			outbounds = append(outbounds, o)
		}
	}
	used := map[string]int{"proxy": 1, "direct": 1}
	for _, o := range outbounds {
		server, _ := o["server"].(string)
		tag, _ := o["tag"].(string)
		if tag = strings.TrimSpace(tag); tag == "" {
			tag = server
		}
		base := tag
		for used[tag] > 0 {
			used[base]++
			tag = fmt.Sprintf("%s %d", base, used[base])
		}
		used[tag]++
		o["tag"] = tag
		data, _ := json.Marshal(o)
		nodes = append(nodes, Node{Tag: tag, Type: fmt.Sprint(o["type"]), Server: server, Config: string(data)})
	}
	return nodes, skipped
}

func b64(s string) (string, bool) {
	s = strings.Map(func(r rune) rune {
		switch r {
		case '\n', '\r', ' ', '=':
			return -1
		case '-':
			return '+'
		case '_':
			return '/'
		}
		return r
	}, s)
	data, err := base64.RawStdEncoding.DecodeString(s)
	return string(data), err == nil
}

func link(line string) (Object, error) {
	scheme, rest, ok := strings.Cut(line, "://")
	if !ok {
		return nil, fmt.Errorf("not a link")
	}
	switch scheme {
	case "vmess":
		return vmess(rest)
	case "ss":
		return shadowsocks(rest)
	case "vless", "trojan", "hysteria2", "hy2", "tuic":
	default:
		return nil, fmt.Errorf("unsupported scheme %q", scheme)
	}
	u, err := url.Parse(line)
	if err != nil {
		return nil, err
	}
	q := u.Query()
	o, err := base(scheme, u.Fragment, u.Hostname(), u.Port())
	if err != nil {
		return nil, err
	}
	user := u.User.Username()
	insecure := q.Get("insecure") == "1" || q.Get("allowInsecure") == "1" || q.Get("allow_insecure") == "1"
	security := q.Get("security")
	switch scheme {
	case "vless":
		o["uuid"] = user
		if f := q.Get("flow"); f != "" {
			o["flow"] = f
		}
	case "trojan":
		o["password"] = user
		if security == "" {
			security = "tls"
		}
	case "hysteria2", "hy2":
		o["type"] = "hysteria2"
		o["password"] = user
		if p, ok := u.User.Password(); ok {
			o["password"] = user + ":" + p
		}
		security = "tls"
		if t := q.Get("obfs"); t != "" {
			o["obfs"] = Object{"type": t, "password": q.Get("obfs-password")}
		}
	case "tuic":
		o["uuid"] = user
		o["password"], _ = u.User.Password()
		if c := q.Get("congestion_control"); c != "" {
			o["congestion_control"] = c
		}
		security = "tls"
	}
	if security == "tls" || security == "reality" {
		o["tls"] = tls(q.Get("sni"), q.Get("alpn"), q.Get("fp"), insecure, q.Get("pbk"), q.Get("sid"))
	}
	path := q.Get("path")
	if q.Get("type") == "grpc" {
		path = q.Get("serviceName")
	}
	return o, transport(o, q.Get("type"), q.Get("host"), path)
}

func base(kind, name, server, port string) (Object, error) {
	p, err := strconv.Atoi(port)
	if server == "" || err != nil || p < 1 || p > 65535 {
		return nil, fmt.Errorf("bad address %q:%q", server, port)
	}
	return Object{"type": kind, "tag": name, "server": server, "server_port": p}, nil
}

func tls(sni, alpn, fingerprint string, insecure bool, publicKey, shortID string) Object {
	t := Object{"enabled": true}
	if sni != "" {
		t["server_name"] = sni
	}
	if alpn != "" {
		t["alpn"] = strings.Split(alpn, ",")
	}
	if insecure {
		t["insecure"] = true
	}
	if publicKey != "" {
		t["reality"] = Object{"enabled": true, "public_key": publicKey, "short_id": shortID}
		if fingerprint == "" {
			fingerprint = "chrome" // reality requires uTLS
		}
	}
	if fingerprint != "" {
		t["utls"] = Object{"enabled": true, "fingerprint": fingerprint}
	}
	return t
}

func transport(o Object, kind, host, path string) error {
	t := Object{"type": kind}
	switch kind {
	case "", "tcp", "raw", "none":
		return nil
	case "ws":
		if p, early, ok := strings.Cut(path, "?ed="); ok {
			path = p
			if n, err := strconv.Atoi(early); err == nil {
				t["max_early_data"] = n
				t["early_data_header_name"] = "Sec-WebSocket-Protocol"
			}
		}
		if host != "" {
			t["headers"] = Object{"Host": host}
		}
		t["path"] = path
	case "grpc":
		t["service_name"] = path
	case "http", "h2":
		t["type"] = "http"
		t["path"] = path
		if host != "" {
			t["host"] = strings.Split(host, ",")
		}
	case "httpupgrade":
		t["path"] = path
		t["host"] = host
	default:
		return fmt.Errorf("unsupported transport %q", kind)
	}
	o["transport"] = t
	return nil
}

func vmess(rest string) (Object, error) {
	data, ok := b64(rest)
	if !ok {
		return nil, fmt.Errorf("vmess: bad base64")
	}
	var v map[string]any
	if err := json.Unmarshal([]byte(data), &v); err != nil {
		return nil, err
	}
	s := func(k string) string {
		if v[k] == nil {
			return ""
		}
		return fmt.Sprint(v[k])
	}
	o, err := base("vmess", s("ps"), s("add"), s("port"))
	if err != nil {
		return nil, err
	}
	o["uuid"] = s("id")
	o["security"] = "auto"
	if c := s("scy"); c != "" {
		o["security"] = c
	}
	if aid, err := strconv.Atoi(s("aid")); err == nil {
		o["alter_id"] = aid
	}
	if s("tls") == "tls" {
		o["tls"] = tls(s("sni"), s("alpn"), s("fp"), false, "", "")
	}
	return o, transport(o, s("net"), s("host"), s("path"))
}

func shadowsocks(rest string) (Object, error) {
	rest, name, _ := strings.Cut(rest, "#")
	name, _ = url.QueryUnescape(name)
	rest, query, _ := strings.Cut(rest, "?")
	if strings.Contains(query, "plugin=") {
		return nil, fmt.Errorf("shadowsocks plugins are not supported")
	}
	rest = strings.TrimSuffix(rest, "/")
	if !strings.Contains(rest, "@") { // legacy: everything in base64
		decoded, ok := b64(rest)
		if !ok {
			return nil, fmt.Errorf("ss: bad base64")
		}
		rest = decoded
	}
	at := strings.LastIndex(rest, "@")
	if at < 0 {
		return nil, fmt.Errorf("ss: no address")
	}
	user, address := rest[:at], rest[at+1:]
	if decoded, ok := b64(user); ok && strings.Contains(decoded, ":") {
		user = decoded
	} else {
		user, _ = url.PathUnescape(user)
	}
	method, password, ok := strings.Cut(user, ":")
	host, port, err := net.SplitHostPort(address)
	if !ok || err != nil {
		return nil, fmt.Errorf("ss: bad link")
	}
	o, err := base("shadowsocks", name, host, port)
	if err != nil {
		return nil, err
	}
	o["method"] = method
	o["password"] = password
	return o, nil
}
