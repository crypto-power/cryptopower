package device

import (
	"fmt"

	"gioui.org/app"
	"gioui.org/io/event"
	"git.wow.st/gmp/jni"
)

//go:generate sh ../mobile/build-android-java.sh

var (
	_Lib = "org/gioui/x/device/device_android"
)

type device struct {
	window *app.Window
	view   uintptr
	// libObject jni.Object
	libClass jni.Class
	methodID jni.MethodID
}

func newDevice(w *app.Window) *device {
	return &device{window: w}
}

func (d *Device) listenEvents(evt event.Event) {
	if evt, ok := evt.(app.AndroidViewEvent); ok {
		d.view = evt.View
		callAndroidSync("bindActivity", "(Landroid/view/View;)V", jni.Value(evt.View))
	}
}

const supportsBackgroundSync = true

func (d *Device) setNativeWalletSync(progress int32, userInitiated bool) {
	interactive := jni.FALSE
	if userInitiated {
		interactive = jni.TRUE
	}
	callAndroidSync("update", "(Landroid/content/Context;IZ)V",
		jni.Value(app.AppContext()), jni.Value(uint32(progress)), jni.Value(interactive))
}

func (d *Device) finishNativeWalletSync(_ bool) {
	callAndroidSync("finish", "()V")
}

func callAndroidSync(method, signature string, args ...jni.Value) {
	if app.AppContext() == 0 {
		return
	}
	err := jni.Do(jni.JVMFor(app.JavaVM()), func(env jni.Env) error {
		loader := jni.ClassLoaderFor(env, jni.Object(app.AppContext()))
		defer jni.DeleteLocalRef(env, loader)
		class, err := jni.LoadClass(env, loader, "org/gioui/x/device/WalletSyncService")
		if err != nil {
			return err
		}
		defer jni.DeleteLocalRef(env, jni.Object(class))
		id := jni.GetStaticMethodID(env, class, method, signature)
		return jni.CallStaticVoidMethod(env, class, id, args...)
	})
	if err != nil {
		fmt.Printf("Android wallet sync: %v\n", err)
	}
}

func (d *Device) init(env jni.Env) error {
	if d.libClass != 0 {
		return nil // Already initialized
	}
	context := app.AppContext()
	class, err := jni.LoadClass(env, jni.ClassLoaderFor(env, jni.Object(context)), _Lib)
	if err != nil {
		return err
	}
	d.libClass = class
	d.methodID = jni.GetStaticMethodID(env, class, "setScreenAwake", "(Landroid/view/View;Z)V")

	return nil
}

func (d *Device) setScreenAwake(isOn bool) error {
	d.window.Run(func() {
		err := jni.Do(jni.JVMFor(app.JavaVM()), func(env jni.Env) error {
			if err := d.init(env); err != nil {
				return err
			}
			value := jni.FALSE
			if isOn {
				value = jni.TRUE
			}
			return jni.CallStaticVoidMethod(env, d.libClass, d.device.methodID,
				jni.Value(d.view),
				jni.Value(value),
			)
		})

		if err != nil {
			fmt.Println(err)
		}
	})
	return nil
}
