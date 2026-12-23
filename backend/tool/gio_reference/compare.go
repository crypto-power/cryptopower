//go:build ignore

// Run with go run compare.go <reference-dir> <flutter-dir> <report.html> [--strict].
package main

import (
	"bytes"
	"encoding/base64"
	"fmt"
	"html"
	"image"
	"image/color"
	"image/png"
	"log"
	"os"
	"path/filepath"
	"strings"
)

func read(file string) image.Image {
	f, err := os.Open(file)
	if err != nil {
		log.Fatal(err)
	}
	defer f.Close()
	img, err := png.Decode(f)
	if err != nil {
		log.Fatal(err)
	}
	return img
}
func encode(img image.Image) string {
	var b bytes.Buffer
	if err := png.Encode(&b, img); err != nil {
		log.Fatal(err)
	}
	return "data:image/png;base64," + base64.StdEncoding.EncodeToString(b.Bytes())
}
func abs(a, b uint32) uint32 {
	if a > b {
		return (a - b) >> 8
	}
	return (b - a) >> 8
}
func main() {
	if len(os.Args) != 4 && (len(os.Args) != 5 || os.Args[4] != "--strict") {
		log.Fatal("Expected two image directories and an output path, optionally --strict")
	}
	refs, err := filepath.Glob(filepath.Join(os.Args[1], "*.png"))
	if err != nil || len(refs) == 0 {
		log.Fatal("Missing Gio references")
	}
	var report strings.Builder
	report.WriteString(`<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>CryptoPower · Gio comparison</title>
<style>body{margin:auto;max-width:1200px;padding:24px;font:16px system-ui;background:#f3f5f6;color:#091440}section{margin:32px 0}header{display:flex;gap:16px;align-items:center;flex-wrap:wrap}h2{font-size:18px}figure{flex:1;margin:0}img{width:100%;border:1px solid #c4cbd2}main{display:flex;gap:12px}figcaption{margin-bottom:10px}summary{cursor:pointer}select{padding:8px;font:inherit}p{line-height:1.5;max-width:70ch}</style>
<h1>CryptoPower · Gio and Flutter</h1>
<p>Gio 8c4ca8b6 and Flutter at 390 × 844, light theme. Each changed pixel counts once, including font smoothing. The black panel shows absolute RGB channel differences. Brighter areas indicate larger differences. The License screen retains the project copyright notice, which differs from the older notice displayed in Gio. Select any image to enlarge it.</p>
<label>Screen <select onchange="for(const s of document.querySelectorAll('section'))s.hidden=this.value!='All'&&s.id!=this.value"><option>All</option>`)
	for _, path := range refs {
		fmt.Fprintf(&report, "<option>%s</option>", html.EscapeString(filepath.Base(path)))
	}
	report.WriteString("</select></label>")
	mismatches := 0
	for _, path := range refs {
		name := filepath.Base(path)
		// Standalone routes exclude wallet navigation when Gio renders just the page body.
		dst := filepath.Join(os.Args[2], name)
		switch name {
		case "15-governance.png", "17-trade.png", "18-cex.png", "19-settings.png":
			dst = filepath.Join(os.Args[2], "gio-"+name)
		}
		a, b := read(path), read(dst)
		if a.Bounds() != b.Bounds() {
			log.Fatalf("%s dimensions differ: %v and %v", name, a.Bounds(), b.Bounds())
		}
		rect := a.Bounds()
		diff := image.NewRGBA(rect)
		changed := 0
		var sum uint64
		for y := 0; y < rect.Dy(); y++ {
			for x := 0; x < rect.Dx(); x++ {
				r, g, bl, alpha := a.At(x, y).RGBA()
				r2, g2, bl2, alpha2 := b.At(x, y).RGBA()
				if r != r2 || g != g2 || bl != bl2 || alpha != alpha2 {
					changed++
				}
				dr, dg, db := abs(r, r2), abs(g, g2), abs(bl, bl2)
				sum += uint64(dr + dg + db)
				diff.SetRGBA(x, y, color.RGBA{uint8(dr), uint8(dg), uint8(db), 255})
			}
		}
		n := float64(rect.Dx() * rect.Dy())
		if changed != 0 {
			mismatches++
		}
		metric := fmt.Sprintf("%d changed pixels (%.2f%%) · Mean absolute RGB difference %.2f / 255", changed, 100*float64(changed)/n, float64(sum)/(3*n))
		fmt.Println(name, metric)
		title := html.EscapeString(name)
		fmt.Fprintf(&report, "<section id='%s'><header><h2>%s</h2>%s</header><main>", title, title, metric)
		for i, img := range []image.Image{a, b, diff} {
			label := []string{"Gio", "Flutter", "Difference"}[i]
			fmt.Fprintf(&report, `<figure><figcaption>%s</figcaption><img loading=lazy alt="%s %s" src="%s" onclick="this.closest('main').style.display=this.closest('main').style.display=='block'?'flex':'block'"></figure>`, label, label, title, encode(img))
		}
		report.WriteString("</main></section>")
	}
	if err := os.WriteFile(os.Args[3], []byte(report.String()), 0644); err != nil {
		log.Fatal(err)
	}
	fmt.Printf("%d of %d screens have differences. Report saved to %s\n", mismatches, len(refs), os.Args[3])
	if mismatches != 0 && len(os.Args) == 5 {
		os.Exit(1)
	}
}
