// stroke-eraser-pen: records the path of each Marker stroke for the stroke-eraser
// xochitl patch.
//
// xochitl doesn't expose a stroke's points to QML, so the patch can't see where the
// eraser went. This program reads the Marker's input device (non-exclusively, so
// xochitl is unaffected) and, after every stroke, writes the stroke's raw digitizer
// points to /tmp/stroke-eraser/last.json. The patch reads that file when an eraser
// stroke ends and maps the points onto the page.
package main

import (
	"encoding/binary"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

const (
	evSyn = 0x00
	evKey = 0x01
	evAbs = 0x03

	synReport = 0x00
	absX      = 0x00
	absY      = 0x01
	btnTouch  = 0x14a
	btnRubber = 0x141

	maxPoints = 4000
)

var outDir = "/tmp/stroke-eraser"

type absInfo struct{ Value, Min, Max, Fuzz, Flat, Res int32 }

// EVIOCGABS(abs) = _IOR('E', 0x40 + abs, struct input_absinfo)
func getAbs(fd uintptr, axis int) (absInfo, error) {
	var ai absInfo
	req := uintptr(2<<30 | uint32(unsafe.Sizeof(ai))<<16 | 'E'<<8 | uint32(0x40+axis))
	_, _, e := syscall.Syscall(syscall.SYS_IOCTL, fd, req, uintptr(unsafe.Pointer(&ai)))
	if e != 0 {
		return ai, e
	}
	return ai, nil
}

func findPenDevice() string {
	names, _ := filepath.Glob("/sys/class/input/event*/device/name")
	for _, n := range names {
		b, err := os.ReadFile(n)
		if err != nil {
			continue
		}
		s := strings.ToLower(string(b))
		if strings.Contains(s, "marker") || strings.Contains(s, "stylus") || strings.Contains(s, "wacom") {
			return "/dev/input/" + filepath.Base(filepath.Dir(filepath.Dir(n)))
		}
	}
	return ""
}

type stroke struct {
	Seq    int     `json:"seq"`
	DownMs int64   `json:"down_ms"`
	UpMs   int64   `json:"up_ms"`
	Rubber bool    `json:"rubber"`
	MaxX   int32   `json:"max_x"`
	MaxY   int32   `json:"max_y"`
	Points []int32 `json:"points"` // x0, y0, x1, y1, ...
}

func writeAtomic(name string, v any) {
	b, err := json.Marshal(v)
	if err != nil {
		return
	}
	tmp := filepath.Join(outDir, "."+name+".tmp")
	if err := os.WriteFile(tmp, b, 0o644); err != nil {
		log.Printf("write: %v", err)
		return
	}
	os.Rename(tmp, filepath.Join(outDir, name))
}

func main() {
	verbose := flag.Bool("v", false, "log every stroke")
	help := flag.Bool("help", false, "show usage")
	flag.Parse()
	if *help {
		fmt.Println("stroke-eraser-pen [-v]: writes the last Marker stroke to", outDir+"/last.json")
		return
	}
	log.SetFlags(0)
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		log.Fatal(err)
	}
	for {
		run(*verbose)
		time.Sleep(5 * time.Second)
	}
}

func run(verbose bool) {
	dev := findPenDevice()
	if dev == "" {
		log.Printf("no Marker input device found")
		return
	}
	f, err := os.Open(dev)
	if err != nil {
		log.Printf("%s: %v", dev, err)
		return
	}
	defer f.Close()
	ax, _ := getAbs(f.Fd(), absX)
	ay, _ := getAbs(f.Fd(), absY)
	log.Printf("reading %s (x 0..%d, y 0..%d)", dev, ax.Max, ay.Max)

	tv := int(unsafe.Sizeof(syscall.Timeval{}))
	size := tv + 8
	buf := make([]byte, size*128)

	var (
		x, y      int32 = ax.Value, ay.Value
		touching  bool
		rubber    bool
		cur       stroke
		seq       int
		lastX     int32 = -1
		lastY     int32 = -1
		pendingUp bool
	)
	for {
		n, err := f.Read(buf)
		if err != nil {
			log.Printf("%s: %v", dev, err)
			return
		}
		for off := 0; off+size <= n; off += size {
			sec := int64(binary.LittleEndian.Uint64(buf[off:]))
			usec := int64(binary.LittleEndian.Uint64(buf[off+8:]))
			e := buf[off+tv:]
			typ := binary.LittleEndian.Uint16(e[0:2])
			code := binary.LittleEndian.Uint16(e[2:4])
			val := int32(binary.LittleEndian.Uint32(e[4:8]))
			ms := sec*1000 + usec/1000
			switch typ {
			case evAbs:
				if code == absX {
					x = val
				} else if code == absY {
					y = val
				}
			case evKey:
				if code == btnRubber {
					rubber = val != 0
				} else if code == btnTouch {
					if val != 0 && !touching {
						touching = true
						cur = stroke{DownMs: ms, Rubber: rubber, MaxX: ax.Max, MaxY: ay.Max}
						lastX, lastY = -1, -1
					} else if val == 0 && touching {
						pendingUp = true
					}
				}
			case evSyn:
				if code != synReport || !touching {
					continue
				}
				// Thin out: keep a point when it moved a little (raw units).
				dx, dy := x-lastX, y-lastY
				if lastX < 0 || dx*dx+dy*dy >= 25 || pendingUp {
					if len(cur.Points) < 2*maxPoints {
						cur.Points = append(cur.Points, x, y)
					}
					lastX, lastY = x, y
				}
				if pendingUp {
					pendingUp, touching = false, false
					seq++
					cur.Seq = seq
					cur.UpMs = ms
					writeAtomic("last.json", cur)
					if verbose {
						log.Printf("stroke %d: %d points, rubber=%v, first=(%d,%d)", seq, len(cur.Points)/2, cur.Rubber, cur.Points[0], cur.Points[1])
					}
				}
			}
		}
	}
}
