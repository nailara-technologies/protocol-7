package AMOS7::InputRouter::X11;
our $VERSION = qw| AMOS7::InputRouter::X11-VERSION.6VWI26Q |;

use v5.32;
use strict;
use warnings;
use English;

use Inline;

my $c_source = do { local $INPUT_RECORD_SEPARATOR; <DATA> };
## the AMOS7 signature block is not C ##
$c_source =~ s|^#,[,.]{60,}\n.*\z||ms;

sub attach {
    ## class method call ##
    shift if @ARG and defined $ARG[0] and $ARG[0] eq __PACKAGE__;
    my $directory = shift;
    my @directory = defined $directory ? ( 'DIRECTORY' => $directory ) : ();
    Inline->bind(
        'C'         => $c_source,
        'LIBS'      => '-lX11 -lXi -lXtst -lXfixes',
        'INC'       => '-I/usr/include',
        'CCFLAGSEX' => '-std=c99',
        @directory,
    );
    return 1;
}

1;

__DATA__
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/XKBlib.h>
#include <X11/extensions/XInput2.h>
#include <X11/extensions/XTest.h>
#include <X11/extensions/Xfixes.h>
#include <stdio.h>
#include <string.h>

static Window p7ir_marker_window = 0;
static GC p7ir_marker_gc = 0;
static long p7ir_motion_remainder_x = 0;
static long p7ir_motion_remainder_y = 0;
/* cursor state : XFixesShowCursor without a prior hide is BadMatch */
static int p7ir_cursor_hidden = 0;
/* last X protocol error, recorded instead of the default handler exit */
static char p7ir_error_text[256] = "";
static unsigned long p7ir_error_count = 0;
static int p7ir_error_handler_set = 0;

static int p7ir_x_error(Display *display, XErrorEvent *error) {
    char text[160];
    text[0] = 0;
    XGetErrorText(display, error->error_code, text, (int) sizeof(text));
    snprintf(p7ir_error_text, sizeof(p7ir_error_text),
        "%s : request %u.%u : resource 0x%lx",
        text, (unsigned int) error->request_code,
        (unsigned int) error->minor_code, (unsigned long) error->resourceid);
    p7ir_error_count++;
    return 0;
}

/* the perl side reads and clears the last recorded error */
SV *p7ir_last_error() {
    SV *result = NULL;
    if (p7ir_error_text[0] == 0)
        return &PL_sv_undef;
    result = newSVpv(p7ir_error_text, 0);
    p7ir_error_text[0] = 0;
    /* the xs wrapper mortalizes an SV * return itself */
    return result;
}

long p7ir_error_count_get() {
    return (long) p7ir_error_count;
}

int p7ir_cursor_is_hidden() {
    return p7ir_cursor_hidden;
}

static void p7ir_store(HV *event, const char *key, SV *value) {
    hv_store(event, key, (I32) strlen(key), value, 0);
}

static int p7ir_is_xtest(Display *display, int sourceid) {
    int count = 0;
    int result = 0;
    XIDeviceInfo *device = XIQueryDevice(display, sourceid, &count);
    if (device != NULL && count > 0 && device[0].name != NULL
        && strstr(device[0].name, "XTEST") != NULL)
        result = 1;
    if (device != NULL)
        XIFreeDeviceInfo(device);
    return result;
}

static void p7ir_query_root(Display *display, int *x, int *y) {
    Window root = DefaultRootWindow(display);
    Window root_return = 0;
    Window child_return = 0;
    int root_x = 0;
    int root_y = 0;
    int win_x = 0;
    int win_y = 0;
    unsigned int mask = 0;
    XQueryPointer(display, root, &root_return, &child_return,
        &root_x, &root_y, &win_x, &win_y, &mask);
    *x = root_x;
    *y = root_y;
}

long p7ir_open(const char *display_name) {
    Display *display = XOpenDisplay(display_name);
    int event = 0;
    int error = 0;
    int major = 2;
    int minor = 0;
    XIEventMask selection;
    unsigned char mask[XIMaskLen(XI_LASTEVENT)];

    /* a protocol error must never exit the zenka : record it instead.
       no XSetIOErrorHandler : xlib exits after it returns anyway */
    if (!p7ir_error_handler_set) {
        XSetErrorHandler(p7ir_x_error);
        p7ir_error_handler_set = 1;
    }
    if (display == NULL)
        return 0;
    p7ir_cursor_hidden = 0;
    if (XIQueryVersion(display, &major, &minor) != Success
        || major < 2
        || !XTestQueryExtension(display, &event, &error, &major, &minor)
        || !XFixesQueryExtension(display, &event, &error)) {
        XCloseDisplay(display);
        return 0;
    }

    memset(mask, 0, sizeof(mask));
    selection.deviceid = XIAllDevices;
    selection.mask_len = sizeof(mask);
    selection.mask = mask;
    XISetMask(mask, XI_RawMotion);
    XISetMask(mask, XI_RawKeyPress);
    XISetMask(mask, XI_RawKeyRelease);
    XISetMask(mask, XI_RawButtonPress);
    XISetMask(mask, XI_RawButtonRelease);
    if (XISelectEvents(display, DefaultRootWindow(display), &selection, 1)
        != Success) {
        XCloseDisplay(display);
        return 0;
    }
    XFlush(display);
    return (long) display;
}

int p7ir_fd(long display_pointer) {
    return ConnectionNumber((Display *) display_pointer);
}

int p7ir_pending(long display_pointer) {
    return XPending((Display *) display_pointer);
}

void p7ir_flush(long display_pointer) {
    XFlush((Display *) display_pointer);
}

int p7ir_take_back(long display_pointer, const char *key_name) {
    Display *display = (Display *) display_pointer;
    Window root = DefaultRootWindow(display);
    KeySym symbol = XStringToKeysym(key_name);
    KeyCode code = XKeysymToKeycode(display, symbol);
    unsigned int masks[4];
    int index = 0;
    if (code == 0)
        return 0;
    masks[0] = 0;
    masks[1] = LockMask;
    masks[2] = Mod2Mask;
    masks[3] = LockMask | Mod2Mask;
    for (index = 0; index < 4; index++)
        XGrabKey(display, (int) code, masks[index], root, True,
            GrabModeAsync, GrabModeAsync);
    XFlush(display);
    return 1;
}

SV *p7ir_next(long display_pointer) {
    Display *display = (Display *) display_pointer;
    XEvent event;
    HV *result = NULL;
    const char *type = NULL;
    XIRawEvent *raw = NULL;
    int pressed = 0;
    int is_key = 0;

    if (!XPending(display))
        return &PL_sv_undef;
    XNextEvent(display, &event);
    if (event.type != GenericEvent || !XGetEventData(display, &event.xcookie))
        return &PL_sv_undef;

    raw = (XIRawEvent *) event.xcookie.data;
    if (event.xcookie.evtype == XI_RawMotion)
        type = "motion";
    else if (event.xcookie.evtype == XI_RawKeyPress
        || event.xcookie.evtype == XI_RawKeyRelease) {
        type = "key";
        is_key = 1;
        pressed = event.xcookie.evtype == XI_RawKeyPress;
    } else if (event.xcookie.evtype == XI_RawButtonPress
        || event.xcookie.evtype == XI_RawButtonRelease) {
        type = "button";
        pressed = event.xcookie.evtype == XI_RawButtonPress;
    }

    if (type != NULL && raw != NULL) {
        int root_x = 0;
        int root_y = 0;
        KeySym symbol = 0;
        const char *key_name = NULL;
        p7ir_query_root(display, &root_x, &root_y);
        result = newHV();
        p7ir_store(result, "type", newSVpv(type, 0));
        p7ir_store(result, "time", newSVuv((UV) raw->time));
        p7ir_store(result, "x", newSViv(root_x));
        p7ir_store(result, "y", newSViv(root_y));
        p7ir_store(result, "device", newSViv(raw->deviceid));
        p7ir_store(result, "synthetic",
            newSViv(p7ir_is_xtest(display, raw->sourceid)));
        if (is_key) {
            symbol = XkbKeycodeToKeysym(display, raw->detail, 0, 0);
            key_name = XKeysymToString(symbol);
            p7ir_store(result, "key", newSVpv(key_name == NULL ? "" : key_name, 0));
            p7ir_store(result, "pressed", newSViv(pressed));
        } else if (strcmp(type, "button") == 0) {
            p7ir_store(result, "button", newSViv(raw->detail));
            p7ir_store(result, "pressed", newSViv(pressed));
        } else {
            double dx = 0;
            double dy = 0;
            double *values = raw->raw_values;
            int index = 0;
            for (index = 0; index < raw->valuators.mask_len * 8; index++) {
                if (XIMaskIsSet(raw->valuators.mask, index)) {
                    if (index == 0)
                        dx = *values;
                    else if (index == 1)
                        dy = *values;
                    values++;
                }
            }
            p7ir_store(result, "dx", newSVnv(dx));
            p7ir_store(result, "dy", newSVnv(dy));
        }
    }

    XFreeEventData(display, &event.xcookie);
    if (result == NULL)
        return &PL_sv_undef;
    /* the xs wrapper mortalizes an SV * return itself */
    return newRV_noinc((SV *) result);
}

int p7ir_grab(long display_pointer) {
    Display *display = (Display *) display_pointer;
    Window root = DefaultRootWindow(display);
    int pointer_status = XGrabPointer(display, root, True,
        PointerMotionMask | ButtonPressMask | ButtonReleaseMask,
        GrabModeAsync, GrabModeAsync, root, None, CurrentTime);
    int keyboard_status = 0;
    if (pointer_status != GrabSuccess)
        return 0;
    keyboard_status = XGrabKeyboard(display, root, True,
        GrabModeAsync, GrabModeAsync, CurrentTime);
    if (keyboard_status != GrabSuccess) {
        XUngrabPointer(display, CurrentTime);
        XFlush(display);
        return 0;
    }
    XFlush(display);
    return 1;
}

void p7ir_ungrab(long display_pointer) {
    Display *display = (Display *) display_pointer;
    XUngrabKeyboard(display, CurrentTime);
    XUngrabPointer(display, CurrentTime);
    XFlush(display);
}

void p7ir_hide_cursor(long display_pointer) {
    Display *display = (Display *) display_pointer;
    if (p7ir_cursor_hidden)
        return;
    XFixesHideCursor(display, DefaultRootWindow(display));
    XFlush(display);
    p7ir_cursor_hidden = 1;
}

void p7ir_show_cursor(long display_pointer) {
    Display *display = (Display *) display_pointer;
    if (!p7ir_cursor_hidden)
        return;
    XFixesShowCursor(display, DefaultRootWindow(display));
    XFlush(display);
    p7ir_cursor_hidden = 0;
}

void p7ir_warp(long display_pointer, int x, int y) {
    Display *display = (Display *) display_pointer;
    Window root = DefaultRootWindow(display);
    XWarpPointer(display, None, root, 0, 0, 0, 0, x, y);
    XSync(display, False);
}

void p7ir_marker(long display_pointer, const char *state, const char *text) {
    Display *display = (Display *) display_pointer;
    Window root = DefaultRootWindow(display);
    if (strcmp(state, "idle") == 0) {
        if (p7ir_marker_window != 0)
            XUnmapWindow(display, p7ir_marker_window);
        XFlush(display);
        return;
    }
    if (p7ir_marker_window == 0) {
        XSetWindowAttributes attributes;
        attributes.override_redirect = True;
        attributes.background_pixel = BlackPixel(display, DefaultScreen(display));
        p7ir_marker_window = XCreateWindow(display, root, 0, 0,
            DisplayWidth(display, DefaultScreen(display)), 25, 0,
            CopyFromParent, InputOutput, CopyFromParent,
            CWOverrideRedirect | CWBackPixel, &attributes);
        p7ir_marker_gc = XCreateGC(display, p7ir_marker_window, 0, NULL);
        XSetForeground(display, p7ir_marker_gc,
            WhitePixel(display, DefaultScreen(display)));
        XStoreName(display, p7ir_marker_window, "protocol-7 input-router");
    }
    XClearWindow(display, p7ir_marker_window);
    XDrawString(display, p7ir_marker_window, p7ir_marker_gc, 13, 17,
        text, (int) strlen(text));
    XMapRaised(display, p7ir_marker_window);
    XFlush(display);
}

void p7ir_inject_key(long display_pointer, const char *key_name, int pressed) {
    Display *display = (Display *) display_pointer;
    KeySym symbol = XStringToKeysym(key_name);
    KeyCode code = XKeysymToKeycode(display, symbol);
    if (code != 0) {
        XTestFakeKeyEvent(display, code, pressed ? True : False, CurrentTime);
        XFlush(display);
    }
}

void p7ir_inject_button(long display_pointer, int button, int pressed) {
    Display *display = (Display *) display_pointer;
    XTestFakeButtonEvent(display, button, pressed ? True : False, CurrentTime);
    XFlush(display);
}

void p7ir_inject_motion(long display_pointer, long dx, long dy) {
    Display *display = (Display *) display_pointer;
    long value_x = dx + p7ir_motion_remainder_x;
    long value_y = dy + p7ir_motion_remainder_y;
    int whole_x = (int) (value_x / 1024);
    int whole_y = (int) (value_y / 1024);
    p7ir_motion_remainder_x = value_x - whole_x * 1024;
    p7ir_motion_remainder_y = value_y - whole_y * 1024;
    XTestFakeRelativeMotionEvent(display, whole_x, whole_y, CurrentTime);
    XFlush(display);
}

void p7ir_close(long display_pointer) {
    Display *display = (Display *) display_pointer;
    if (p7ir_marker_gc != 0) {
        XFreeGC(display, p7ir_marker_gc);
        p7ir_marker_gc = 0;
    }
    if (p7ir_marker_window != 0) {
        XDestroyWindow(display, p7ir_marker_window);
        p7ir_marker_window = 0;
    }
    p7ir_cursor_hidden = 0;
    XCloseDisplay(display);
}

#,,,,,,.,,...,.,,,..,,,,.,,.,,,,.,...,.,.,..,,..,,...,..,,...,,,.,,,,,,..,,,.,
#B3B2YOQOUBCCD7ENQJE4NJYZHFNYUEIW3OFXZSIAF6ZJ4UNE6D3RBA3V73WNIE5LU6XSKSNWFCBR6
#\\\|KV7FKHFR3PQFQULCNAK76OTDHJILV3CA7HAYCVZ4MHAKKG65U2B \ / AMOS7 \ YOURUM ::
#\[7]UM6NDZALGZADJRKXDMUJEQRUQJZY2WIW5X2JYWF7BQWAK7GLPYDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
