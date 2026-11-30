// Test the legacy GLX server and client together in the Vinix guest.
module main

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <GL/glx.h>
#flag -lGL
#flag -lX11

@[typedef]
struct C.XVisualInfo {
	depth int
}

fn C.XOpenDisplay(&char) voidptr
fn C.XDefaultScreen(voidptr) int
fn C.XRootWindow(voidptr, int) u64
fn C.XCreatePixmap(voidptr, u64, u32, u32, u32) u64
fn C.XFreePixmap(voidptr, u64) int
fn C.XFree(voidptr) int
fn C.XCloseDisplay(voidptr) int
fn C.glXChooseVisual(voidptr, int, &int) &C.XVisualInfo
fn C.glXCreateGLXPixmap(voidptr, &C.XVisualInfo, u64) u64
fn C.glXDestroyGLXPixmap(voidptr, u64)
fn C.glXCreateContext(voidptr, &C.XVisualInfo, voidptr, int) voidptr
fn C.glXMakeCurrent(voidptr, u64, voidptr) int
fn C.glXIsDirect(voidptr, voidptr) int
fn C.glXDestroyContext(voidptr, voidptr)
fn C.glClearColor(f32, f32, f32, f32)
fn C.glClear(u32)
fn C.glReadBuffer(u32)
fn C.glReadPixels(int, int, int, int, u32, u32, voidptr)
fn C.glGetError() u32

fn main() {
	display := C.XOpenDisplay(unsafe { nil })
	assert display != unsafe { nil }
	defer { C.XCloseDisplay(display) }
	screen := C.XDefaultScreen(display)
	mut attributes := [int(C.GLX_RGBA), C.GLX_RED_SIZE, 8, C.GLX_GREEN_SIZE, 8, C.GLX_BLUE_SIZE, 8, 0]!
	visual := C.glXChooseVisual(display, screen, &attributes[0])
	assert visual != unsafe { nil }
	defer { C.XFree(visual) }
	pixmap := C.XCreatePixmap(display, C.XRootWindow(display, screen), 1, 1, u32(visual.depth))
	assert pixmap != 0
	defer { C.XFreePixmap(display, pixmap) }
	drawable := C.glXCreateGLXPixmap(display, visual, pixmap)
	assert drawable != 0
	defer { C.glXDestroyGLXPixmap(display, drawable) }
	context := C.glXCreateContext(display, visual, unsafe { nil }, C.False)
	assert context != unsafe { nil }
	defer { C.glXDestroyContext(display, context) }
	assert C.glXIsDirect(display, context) == C.False
	assert C.glXMakeCurrent(display, drawable, context) != C.False
	defer { C.glXMakeCurrent(display, 0, unsafe { nil }) }
	C.glClearColor(0, 1, 0, 1)
	C.glClear(C.GL_COLOR_BUFFER_BIT)
	C.glReadBuffer(C.GL_FRONT)
	mut pixel := [4]u8{}
	C.glReadPixels(0, 0, 1, 1, C.GL_RGBA, C.GL_UNSIGNED_BYTE, &pixel[0])
	assert C.glGetError() == C.GL_NO_ERROR
	assert pixel[0] == 0 && pixel[1] == 255 && pixel[2] == 0
	println('Indirect GLX rendered a green pixel in Xvfb.')
}
