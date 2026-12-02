// goast counts goroutine creation sites and concurrency primitive usages in a Go repository,
// to reproduce the paper's Table 2 (goroutine creation sites) and Table 4 (concurrency primitive usage).
//
// Usage:
//
//	go run ./tools/goast -root ../vendor/etcd -json ../out/static_etcd.json
//
// The counting rules are documented in config/apps.yaml under static_rules; the paper does not publish its tool,
// so this is a "same-method reimplementation" -- once the rules are frozen they must not change, or the figures stop
// being comparable.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

// Counts corresponds to the columns of the paper's Table 2 / Table 4.
type Counts struct {
	GoStmtNormal    int `json:"go_stmt_normal"`    // goroutine created from a plain function
	GoStmtAnonymous int `json:"go_stmt_anonymous"` // goroutine created from an anonymous function
	Mutex           int `json:"mutex"`             // strict rule: calls whose receiver can be inferred as Mutex/RWMutex
	LockCalls       int `json:"lock_calls"`        // mechanical rule: .Lock/.Unlock/.RLock/.RUnlock call sites, receiver type ignored
	Atomic          int `json:"atomic"`
	Once            int `json:"once"`
	WaitGroup       int `json:"waitgroup"`
	Cond            int `json:"cond"`
	ChanMake        int `json:"chan_make"`
	ChanSend        int `json:"chan_send"`
	ChanRecv        int `json:"chan_recv"`
	Select          int `json:"select"`
	MiscPool        int `json:"misc_pool"`    // the paper's Misc column rule: sync.Pool reference sites
	MiscContext     int `json:"misc_context"` // diagnostic only: context.* call sites (not the paper's rule)
	Files           int `json:"files"`
	Lines           int `json:"lines"`
	ParseErrors     int `json:"parse_errors"`
	// Files that failed to parse and why. This must be recorded: silently counting them means a "small number of
	// failures" can never be traced to a root cause.
	ParseErrorFiles []string `json:"parse_error_files,omitempty"`
	Root            string   `json:"root"`
}

// Chan total; the paper's chan column should correspond to this (rules in config).
func (c Counts) Chan() int { return c.ChanMake + c.ChanSend + c.ChanRecv }

type stringList []string

func (s *stringList) String() string { return strings.Join(*s, ",") }
func (s *stringList) Set(v string) error {
	*s = append(*s, v)
	return nil
}

// ---------- type inference (lightweight heuristics, no full type-check) ----------

// kindOf maps an expression to a primitive kind: mutex / once / waitgroup / cond / atomic / misc.
func kindOf(e ast.Expr) string {
	sel, ok := e.(*ast.SelectorExpr)
	if !ok {
		return ""
	}
	pkg, ok := sel.X.(*ast.Ident)
	if !ok {
		return ""
	}
	switch pkg.Name {
	case "sync":
		switch sel.Sel.Name {
		case "Mutex", "RWMutex":
			return "mutex"
		case "Once":
			return "once"
		case "WaitGroup":
			return "waitgroup"
		case "Cond":
			return "cond"
		}
	case "atomic":
		return "atomic"
	case "context":
		return "misc"
	}
	// Project-specific wrapper types: cockroachdb wraps every standard-library lock
	// (pkg/util/syncutil.Mutex, 165 occurrences across the repo, versus 1 for sync.Mutex),
	// so matching only the "sync" package name would drive its lock count to zero. Fall back on the type name.
	switch sel.Sel.Name {
	case "Mutex", "RWMutex":
		return "mutex"
	case "Once":
		return "once"
	case "WaitGroup":
		return "waitgroup"
	case "Cond":
		return "cond"
	}
	return ""
}

// isLockMethod reports whether the method name is a lock operation.
func isLockMethod(s string) bool {
	return s == "Lock" || s == "Unlock" || s == "RLock" || s == "RUnlock"
}

// collectHints collects variable name -> primitive kind, covering var declarations, := composite literals, and struct fields.
func collectHints(f *ast.File, hints map[string]string) {
	ast.Inspect(f, func(n ast.Node) bool {
		switch x := n.(type) {
		case *ast.ValueSpec: // var wg sync.WaitGroup
			if x.Type != nil {
				if k := kindOf(x.Type); k != "" {
					for _, nm := range x.Names {
						hints[nm.Name] = k
					}
				}
			}
			// wg := sync.WaitGroup{}
			for i, nm := range x.Names {
				if i < len(x.Values) {
					if cl, ok := x.Values[i].(*ast.CompositeLit); ok {
						if k := kindOf(cl.Type); k != "" {
							hints[nm.Name] = k
						}
					}
					if ue, ok := x.Values[i].(*ast.UnaryExpr); ok { // &sync.WaitGroup{}
						if cl, ok := ue.X.(*ast.CompositeLit); ok {
							if k := kindOf(cl.Type); k != "" {
								hints[nm.Name] = k
							}
						}
					}
				}
			}
		case *ast.StructType: // fields: wg sync.WaitGroup
			if x.Fields != nil {
				for _, fld := range x.Fields.List {
					if fld.Type == nil {
						continue
					}
					if k := kindOf(fld.Type); k != "" {
						for _, nm := range fld.Names {
							hints[nm.Name] = k
						}
					}
				}
			}
		}
		return true
	})
}

// recvName takes the call receiver's name: wg.Add -> "wg"; x.wg.Add -> "wg".
func recvName(e ast.Expr) string {
	switch v := e.(type) {
	case *ast.Ident:
		return v.Name
	case *ast.SelectorExpr:
		return v.Sel.Name
	case *ast.StarExpr:
		return recvName(v.X)
	case *ast.ParenExpr:
		return recvName(v.X)
	}
	return ""
}

// ---------- counting ----------

func count(f *ast.File, hints map[string]string, c *Counts) {
	ast.Inspect(f, func(n ast.Node) bool {
		switch x := n.(type) {
		case *ast.GoStmt:
			if _, ok := x.Call.Fun.(*ast.FuncLit); ok {
				c.GoStmtAnonymous++
			} else {
				c.GoStmtNormal++
			}
			return true

		case *ast.SendStmt:
			c.ChanSend++

		case *ast.UnaryExpr:
			if x.Op == token.ARROW {
				c.ChanRecv++
			}

		case *ast.SelectStmt:
			c.Select++

		case *ast.CallExpr:
			switch fn := x.Fun.(type) {
			case *ast.Ident:
				if fn.Name == "make" && len(x.Args) > 0 {
					if _, ok := x.Args[0].(*ast.ChanType); ok {
						c.ChanMake++
					}
				}
			case *ast.SelectorExpr:
				method := fn.Sel.Name
				// mechanical rule: ignore the receiver and count every lock-method call.
				// This holds for wrapper types, embedded mutexes and cross-file definitions, and can be checked with grep.
				if isLockMethod(method) {
					c.LockCalls++
				}
				// method calls on variables/fields: disambiguate via hints.
				// Hints must be consulted before the package name -- the receiver of mu.Lock() is itself an *ast.Ident,
				// so taking the package-name branch and returning first would swallow every lock taken directly on a local.
				switch hints[recvName(fn.X)] {
				case "mutex":
					if isLockMethod(method) {
						c.Mutex++
					}
					return true
				case "waitgroup":
					switch method {
					case "Add", "Done", "Wait":
						c.WaitGroup++
					}
					return true
				case "cond":
					switch method {
					case "Wait", "Signal", "Broadcast":
						c.Cond++
					}
					return true
				case "once":
					if method == "Do" {
						c.Once++
					}
					return true
				}
				if pkg, ok := fn.X.(*ast.Ident); ok {
					switch pkg.Name {
					case "atomic":
						c.Atomic++
					case "context":
						c.MiscContext++
					}
				}
			}

		case *ast.SelectorExpr:
			// The paper's Table 4 Misc column = sync.Pool.
			// Evidence: etcd's column is 0 (etcd has 277 context uses, ruling out the context rule),
			// and boltdb=2, docker=14 match this rule one by one. See out/table2_table4_compare.md.
			if id, ok := x.X.(*ast.Ident); ok && id.Name == "sync" && x.Sel.Name == "Pool" {
				c.MiscPool++
			}
		}
		return true
	})
}

func main() {
	root := flag.String("root", ".", "repository root")
	out := flag.String("json", "", "output JSON path; empty prints to stdout")
	includeTests := flag.Bool("include-tests", false, "count *_test.go too (the paper's rule is unknown; excluded by default)")
	includeVendor := flag.Bool("include-vendor", false, "count vendor/ too (the paper's LOC denominator includes vendor; whether the creation-site numerator does is unverified, hence the switch)")
	var skips stringList
	flag.Var(&skips, "skip", "extra directory names to skip, repeatable (vendor is skipped by default)")
	flag.Parse()

	skipSet := map[string]bool{"vendor": true, ".git": true, "third_party": true}
	if *includeVendor {
		delete(skipSet, "vendor")
	}
	for _, s := range skips {
		skipSet[s] = true
	}

	c := Counts{Root: *root}
	fset := token.NewFileSet()

	err := filepath.WalkDir(*root, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			fmt.Fprintf(os.Stderr, "[walk] %v\n", err)
			if d != nil && d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() {
			if skipSet[d.Name()] {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".go") {
			return nil
		}
		if !*includeTests && strings.HasSuffix(path, "_test.go") {
			return nil
		}
		src, rerr := os.ReadFile(path)
		if rerr != nil {
			fmt.Fprintf(os.Stderr, "[read] %s: %v\n", path, rerr)
			c.ParseErrors++
			c.ParseErrorFiles = append(c.ParseErrorFiles, path+": read: "+rerr.Error())
			return nil
		}
		c.Lines += strings.Count(string(src), "\n") + 1

		f, perr := parser.ParseFile(fset, path, src, parser.SkipObjectResolution)
		if perr != nil {
			c.ParseErrors++
			c.ParseErrorFiles = append(c.ParseErrorFiles, path+": parse: "+perr.Error())
			fmt.Fprintf(os.Stderr, "[parse] %s: %v\n", path, perr)
			return nil
		}
		c.Files++
		hints := make(map[string]string)
		collectHints(f, hints)
		count(f, hints, &c)
		return nil
	})
	if err != nil {
		fmt.Fprintf(os.Stderr, "walk error: %v\n", err)
		os.Exit(1)
	}

	buf, _ := json.MarshalIndent(c, "", "  ")
	if *out == "" {
		fmt.Println(string(buf))
		return
	}
	if werr := os.WriteFile(*out, buf, 0o644); werr != nil {
		fmt.Fprintf(os.Stderr, "write error: %v\n", werr)
		os.Exit(1)
	}
	fmt.Fprintf(os.Stderr, "files=%d lines=%d goroutine_sites=%d mutex=%d lock_calls=%d chan=%d\n",
		c.Files, c.Lines, c.GoStmtNormal+c.GoStmtAnonymous, c.Mutex, c.LockCalls, c.Chan())
}
