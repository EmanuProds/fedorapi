package main

import (
	"bytes"
	"testing"
)

// Guarantees the patch central invariant: every old variant has
// exactly the size of the new snippet (in-place asar swap).
func TestPatchLengths(t *testing.T) {
	for _, p := range patches() {
		ok := false
		for _, v := range p.old {
			if len(v) == len(p.new) {
				ok = true
			}
		}
		if !ok {
			t.Errorf("%s: no variant has %d bytes", p.label, len(p.new))
		}
	}
}

// The structural locator must find exactly the platform test
// inside a synthetic renderer with the real bundle shape.
func TestStructuralLocator(t *testing.T) {
	bt := "\x60"
	sample := "x=N(()=>q.platform===" + bt + "desktop" + bt + "&&q.os===" + bt + "macos" + bt + ")," +
		"a=N(()=>t.platform===" + bt + "desktop" + bt + "&&t.os===" + bt + "windows" + bt + "))" +
		"z=1;render(`settings-window`)"
	var p patch
	for _, cand := range patches() {
		if cand.locator != nil {
			p = cand
		}
	}
	s, ok := findSite([]byte(sample), p)
	if !ok {
		t.Fatal("locator did not find the snippet")
	}
	if string(s.current) != "==="+bt+"windows"+bt {
		t.Errorf("grupo= %q, esperado ===`windows`", s.current)
	}
	if len(s.current) != len(s.target) {
		t.Errorf("tamanhos diferem: %d != %d", len(s.current), len(s.target))
	}
	// Already patched state: the target reverses (idempotency/revert).
	patchedSample := bytes.Replace([]byte(sample), s.current, p.new, 1)
	s2, ok := findSite(patchedSample, p)
	if !ok || !isPatched(s2.current, p.new) {
		t.Errorf("patched state not recognized: ok=%v", ok)
	}
}

func TestLiteralVariants(t *testing.T) {
	ps := patches()
	p := ps[0] // frameless, literal simples
	data := []byte("aa" + string(p.old[0]) + "bb")
	s, ok := findSite(data, p)
	if !ok {
		t.Fatal("literal variant not found")
	}
	if s.offset != 2 {
		t.Errorf("offset=%d, esperado 2", s.offset)
	}
}
