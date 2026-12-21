package flutterbridge

import (
	"bytes"
	"errors"
	"fmt"
	"os"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/crypto-power/cryptopower/libwallet"
	"github.com/crypto-power/cryptopower/libwallet/utils"
	"github.com/decred/slog"
)

// Log files are private to this bridge. Never open legacy plaintext logs or
// accept a path from RPC, including when the app reuses an old data directory.
const (
	logSegmentBytes = 256 << 10
	logPageBytes    = 16 << 10
	logRolls        = 3
	cursorStride    = 1 << 20 // encode the immutable segment number and byte offset
)

var errReadLog = errors.New("diagnostic log unavailable")

type diagnosticLogs struct {
	root    *os.Root
	minimum atomic.Uint32
	app     *diagnosticLog
	wallets map[utils.AssetType]*diagnosticLog
}

type diagnosticLog struct {
	owner          *diagnosticLogs
	name           string
	mu             sync.Mutex
	active         *os.File
	size           int64
	segment        uint64
	closed, failed bool
}

// Use a separate root for each component. A symlink must never redirect the
// viewer to an unrelated file, even one inside the wallet database directory.
func diagnosticRoot(base string, network utils.NetworkType) *os.Root {
	root, err := os.OpenRoot(base)
	if err != nil {
		return nil
	}
	for _, name := range []string{"logs", string(network), "flutter"} {
		if err := root.Mkdir(name, 0700); err != nil && !errors.Is(err, os.ErrExist) {
			root.Close()
			return nil
		}
		info, err := root.Lstat(name)
		if err != nil || !info.IsDir() {
			root.Close()
			return nil
		}
		next, err := root.OpenRoot(name)
		root.Close()
		if err != nil {
			return nil
		}
		root = next
	}
	return root
}

func newDiagnosticLogs(base string, network utils.NetworkType) *diagnosticLogs {
	d := &diagnosticLogs{root: diagnosticRoot(base, network)}
	d.minimum.Store(uint32(slog.LevelOff))
	file := func(name string) *diagnosticLog {
		return &diagnosticLog{owner: d, name: name, segment: logRolls + 1}
	}
	d.app = file(libwallet.LogFilename)
	// Gio's wallet.LogFile() is shared by wallets of the same asset.
	d.wallets = map[utils.AssetType]*diagnosticLog{
		utils.DCRWalletAsset: file("dcr.log"),
		utils.BTCWalletAsset: file("btc.log"),
		utils.LTCWalletAsset: file("ltc.log"),
	}
	return d
}

func (d *diagnosticLogs) setLevel(level string) {
	v, ok := slog.LevelFromString(level)
	if !ok {
		v = slog.LevelInfo
	}
	d.minimum.Store(uint32(v))
}

func (d *diagnosticLogs) close() {
	d.minimum.Store(uint32(slog.LevelOff))
	d.app.close()
	for _, l := range d.wallets {
		l.close()
	}
	if d.root != nil {
		d.root.Close()
	}
}

func (l *diagnosticLog) close() {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.closed = true
	if l.active != nil {
		l.active.Close()
		l.active = nil
	}
}

func (l *diagnosticLog) filename(roll int) string {
	if roll == 0 {
		return l.name
	}
	return l.name + "." + strconv.Itoa(roll)
}

// Check the opened descriptor as well as the directory entry. Rotated files
// must be regular, private and bounded just like the active file.
func (l *diagnosticLog) open(roll int, write bool) (*os.File, int64, error) {
	root, name := l.owner.root, l.filename(roll)
	info, err := root.Lstat(name)
	flags := os.O_RDONLY
	if write {
		flags = os.O_WRONLY | os.O_APPEND
	}
	if errors.Is(err, os.ErrNotExist) && write {
		flags |= os.O_CREATE | os.O_EXCL
	} else if err != nil {
		return nil, 0, err
	} else if !info.Mode().IsRegular() || (runtime.GOOS != "windows" && info.Mode().Perm()&0077 != 0) || info.Size() > logSegmentBytes {
		return nil, 0, errReadLog
	}
	f, err := root.OpenFile(name, flags, 0600)
	if err != nil {
		return nil, 0, err
	}
	actual, err := f.Stat()
	if err != nil || !actual.Mode().IsRegular() || (info != nil && !os.SameFile(actual, info)) || actual.Size() > logSegmentBytes {
		f.Close()
		return nil, 0, errReadLog
	}
	return f, actual.Size(), nil
}

func (l *diagnosticLog) rotate() error {
	if err := l.active.Close(); err != nil {
		return err
	}
	l.active = nil
	for i := logRolls; i > 0; i-- {
		err := l.owner.root.Rename(l.filename(i-1), l.filename(i))
		if err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
	}
	l.segment++
	return nil
}

func (l *diagnosticLog) write(line string) error {
	if l.active == nil {
		var err error
		l.active, l.size, err = l.open(0, true)
		if err != nil {
			return err
		}
	}
	if l.size+int64(len(line)) > logSegmentBytes {
		if err := l.rotate(); err != nil {
			return err
		}
		return l.write(line)
	}
	n, err := l.active.WriteString(line)
	l.size += int64(n)
	return err
}

// Only fixed bridge labels and reviewed subsystem descriptions reach add.
// Logging failures must not interrupt sync or surface filesystem paths.
func (l *diagnosticLog) add(level slog.Level, message string) {
	if l == nil || l.owner.root == nil || uint32(level) < l.owner.minimum.Load() || len(message) > 512 || strings.ContainsAny(message, "\r\n") {
		return
	}
	line := fmt.Sprintf("%s [%s] %s\n", time.Now().Format("2006-01-02 15:04:05.000"), level, message)
	l.mu.Lock()
	defer l.mu.Unlock()
	if !l.closed && !l.failed {
		l.failed = l.write(line) != nil
	}
}

// A cursor points to an exclusive end offset, stable even as the active file
// grows or rolls. Never return a partial record at a page boundary. If a user
// outlives all the retained rolls they must refresh to the latest page.
func (l *diagnosticLog) page(cursor *uint64) (object, error) {
	if l == nil || l.owner.root == nil {
		return nil, errReadLog
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.closed || l.failed {
		return nil, errReadLog
	}
	roll, end := 0, int64(0)
	if cursor != nil {
		segment := *cursor / cursorStride
		if segment > l.segment || l.segment-segment > logRolls {
			return nil, errReadLog
		}
		roll, end = int(l.segment-segment), int64(*cursor%cursorStride)
		if end == 0 {
			return nil, errReadLog
		}
	}
	f, size, err := l.open(roll, false)
	if errors.Is(err, os.ErrNotExist) && cursor == nil {
		return object{"log": ""}, nil
	}
	if err != nil || f == nil {
		return nil, errReadLog
	}
	defer f.Close()
	if cursor == nil {
		end = size
	}
	if end > size {
		return nil, errReadLog
	}
	start := max(int64(0), end-logPageBytes)
	data := make([]byte, end-start)
	if _, err := f.ReadAt(data, start); err != nil {
		return nil, errReadLog
	}
	if len(data) > 0 && data[len(data)-1] != '\n' {
		return nil, errReadLog
	}
	if start > 0 {
		skip := bytes.IndexByte(data, '\n') + 1
		if skip == 0 || skip == len(data) {
			return nil, errReadLog
		}
		start += int64(skip)
		data = data[skip:]
	}
	result := object{"log": strings.TrimSuffix(string(data), "\n")}
	if start > 0 {
		result["cursor"] = (l.segment-uint64(roll))*cursorStride + uint64(start)
	} else if roll < logRolls {
		older, n, err := l.open(roll+1, false)
		if err == nil {
			older.Close()
			if n > 0 {
				result["cursor"] = (l.segment-uint64(roll)-1)*cursorStride + uint64(n)
			}
		} else if !errors.Is(err, os.ErrNotExist) {
			return nil, errReadLog
		}
	}
	return result, nil
}
