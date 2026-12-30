package preset

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestPresets(t *testing.T) {
	rulesDir, _ := filepath.Abs("../data/rules")
	bin, _ := filepath.Abs("../bin/sing-box")
	files, _ := filepath.Glob("../data/preset/*.json")
	if len(files) == 0 {
		t.Fatal("no presets")
	}
	for _, f := range files {
		t.Run(filepath.Base(f), func(t *testing.T) {
			data, err := os.ReadFile(f)
			if err != nil {
				t.Fatal(err)
			}
			// Turn every rule on so all rule sets are exercised.
			var all struct{ Rules []Rule }
			if err := json.Unmarshal(data, &all); err != nil {
				t.Fatal(err)
			}
			on := map[string]bool{}
			for _, r := range all.Rules {
				on[r.Name] = true
			}
			route, missing, err := Route(data, rulesDir, on)
			if err != nil {
				t.Fatal(err)
			}
			t.Logf("%d rules, %d rule sets, missing %v", len(route["rules"].([]Object)), len(route["rule_set"].([]Object)), missing)
			if len(route["rules"].([]Object)) == 0 {
				t.Fatal("no rules built")
			}
			if _, err := os.Stat(bin); err != nil {
				t.Skip("core/bin/sing-box not built, config not checked")
			}
			cfg, _ := json.Marshal(Object{
				"outbounds": []Object{{"type": "direct", "tag": "direct"}, {"type": "direct", "tag": "proxy"}},
				"route":     route,
			})
			path := filepath.Join(t.TempDir(), "config.json")
			if err := os.WriteFile(path, cfg, 0o600); err != nil {
				t.Fatal(err)
			}
			if out, err := exec.Command(bin, "check", "-c", path).CombinedOutput(); err != nil {
				t.Fatalf("sing-box check: %v\n%s", err, out)
			}
		})
	}
}
