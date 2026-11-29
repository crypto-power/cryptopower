package device

/*
#cgo CFLAGS: -x objective-c -fobjc-arc
#cgo LDFLAGS: -framework Foundation -framework BackgroundTasks
#import "device_ios.h"
*/
import "C"
import (
	"sync/atomic"

	"gioui.org/app"
	"gioui.org/io/event"
)

const supportsBackgroundSync = true

var syncingDevice atomic.Pointer[Device]

func (d *Device) setNativeWalletSync(progress int32, userInitiated bool) {
	syncingDevice.Store(d)
	C.updateWalletSync(C.int(progress), C.bool(userInitiated))
}

func (d *Device) finishNativeWalletSync(success bool) {
	C.finishWalletSync(C.bool(success))
}

//export cancelNativeWalletSync
func cancelNativeWalletSync() {
	if d := syncingDevice.Load(); d != nil {
		d.cancelWalletSync()
	}
}

type device struct {
	window *app.Window
	view   uintptr
}

func newDevice(w *app.Window) *device {
	return &device{window: w}
}

func (d *Device) setScreenAwake(isOn bool) error {
	d.window.Run(func() {
		C.setScreenAwake(C.bool(isOn))
	})
	return nil
}

func (d *Device) listenEvents(evt event.Event) {
	if evt, ok := evt.(app.UIKitViewEvent); ok {
		d.view = evt.ViewController
	}
}
