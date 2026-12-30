// Package preset turns a country preset into a sing-box "route" section.
package preset

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

type Rule struct {
	Name          string   `json:"name"`
	Outbound      string   `json:"outbound"`
	Enabled       bool     `json:"switch"`
	RuleSets      []string `json:"rule_set_build_in"`
	DomainSuffix  []string `json:"domain_suffix"`
	DomainKeyword []string `json:"domain_keyword"`
	IPCIDR        []string `json:"ip_cidr"`
	ProcessName   []string `json:"processName"`
}

type Object = map[string]any

// Route builds the route section. toggles overrides a rule's default on/off by
// name. Outbounds tagged "direct" and "proxy" must exist in the final config.
// Rule sets with no file in rulesDir are returned in missing and left out.
func Route(data []byte, rulesDir string, toggles map[string]bool) (route Object, missing []string, err error) {
	var file struct{ Rules []Rule }
	if err = json.Unmarshal(data, &file); err != nil {
		return nil, nil, err
	}
	rules, sets := []Object{}, []Object{}
	seen := map[string]bool{}
	for _, r := range file.Rules {
		enabled := r.Enabled
		if v, ok := toggles[r.Name]; ok {
			enabled = v
		}
		if !enabled {
			continue
		}
		var target Object
		switch r.Outbound {
		case "block":
			target = Object{"action": "reject"}
		case "direct":
			target = Object{"outbound": "direct"}
		case "currentSelected":
			target = Object{"outbound": "proxy"}
		default:
			return nil, nil, fmt.Errorf("rule %q: unknown outbound %q", r.Name, r.Outbound)
		}
		var tags []string
		for _, tag := range r.RuleSets {
			kind, name, _ := strings.Cut(tag, ":")
			path := filepath.Join(rulesDir, kind, name+".srs")
			if _, err := os.Stat(path); err != nil {
				missing = append(missing, tag)
				continue
			}
			tags = append(tags, tag)
			if !seen[tag] {
				seen[tag] = true
				sets = append(sets, Object{"type": "local", "tag": tag, "format": "binary", "path": path})
			}
		}
		// One sing-box rule per matcher group: fields inside one rule are
		// ANDed across groups, and a preset entry means "any of these".
		add := func(match Object) {
			for k, v := range target {
				match[k] = v
			}
			rules = append(rules, match)
		}
		if len(tags) > 0 {
			add(Object{"rule_set": tags})
		}
		if len(r.DomainSuffix)+len(r.DomainKeyword)+len(r.IPCIDR) > 0 {
			m := Object{}
			for k, v := range map[string][]string{"domain_suffix": r.DomainSuffix, "domain_keyword": r.DomainKeyword, "ip_cidr": r.IPCIDR} {
				if len(v) > 0 {
					m[k] = v
				}
			}
			add(m)
		}
		if len(r.ProcessName) > 0 {
			add(Object{"process_name": r.ProcessName})
		}
	}
	return Object{"rules": rules, "rule_set": sets, "final": "proxy"}, missing, nil
}
