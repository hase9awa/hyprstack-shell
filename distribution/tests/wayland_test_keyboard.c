#define _GNU_SOURCE
// Build with wayland-client, xkbcommon and the wayland-scanner generated
// client header for virtual-keyboard-unstable-v1 (virtual-keyboard.h).
// Sends one key combination, such as "ctrl+c", to the compositor's seat.
#include <wayland-client.h>
#include <linux/input-event-codes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <xkbcommon/xkbcommon.h>
#include "virtual-keyboard.h"

static struct zwp_virtual_keyboard_manager_v1 *manager;
static struct wl_seat *seat;
static uint32_t timestamp;

static void global(void *data, struct wl_registry *registry, uint32_t name,
                   const char *interface, uint32_t version) {
    (void)data; (void)version;
    if (!strcmp(interface, zwp_virtual_keyboard_manager_v1_interface.name))
        manager = wl_registry_bind(registry, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
    else if (!strcmp(interface, wl_seat_interface.name) && !seat)
        seat = wl_registry_bind(registry, name, &wl_seat_interface, 4);
}
static void removed(void *data, struct wl_registry *registry, uint32_t name) {
    (void)data; (void)registry; (void)name;
}
static const struct wl_registry_listener listener = {global, removed};

static int key_code(const char *name) {
    if (!strcmp(name, "ctrl")) return KEY_LEFTCTRL;
    if (!strcmp(name, "alt")) return KEY_LEFTALT;
    if (!strcmp(name, "shift")) return KEY_LEFTSHIFT;
    if (!strcmp(name, "super")) return KEY_LEFTMETA;
    if (!strcmp(name, "escape")) return KEY_ESC;
    if (!strcmp(name, "return") || !strcmp(name, "enter")) return KEY_ENTER;
    if (!strcmp(name, "delete")) return KEY_DELETE;
    if (!strcmp(name, "f2")) return KEY_F2;
    if (!strcmp(name, "space")) return KEY_SPACE;
    if (strlen(name) == 1 && name[0] >= 'a' && name[0] <= 'z') {
        // Evdev letter codes follow the keyboard rows, not the alphabet.
        static const int letters[] = {
            30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50,
            49, 24, 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44,
        };
        return letters[name[0] - 'a'];
    }
    return -1;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) return 3;
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &listener, NULL);
    wl_display_roundtrip(display);
    if (!manager || !seat) return 4;
    struct zwp_virtual_keyboard_v1 *keyboard =
        zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(manager, seat);

    struct xkb_context *context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    struct xkb_keymap *keymap = xkb_keymap_new_from_names(context, NULL, XKB_KEYMAP_COMPILE_NO_FLAGS);
    char *text = xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1);
    size_t length = strlen(text) + 1;
    int fd = memfd_create("keymap", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, (off_t)length) < 0) return 5;
    void *mapped = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    memcpy(mapped, text, length);
    munmap(mapped, length);
    zwp_virtual_keyboard_v1_keymap(keyboard, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, (uint32_t)length);
    close(fd);

    char spec[256];
    snprintf(spec, sizeof(spec), "%s", argv[1]);
    char *parts[8];
    int count = 0;
    for (char *part = strtok(spec, "+"); part && count < 8; part = strtok(NULL, "+"))
        parts[count++] = part;
    if (count == 0) return 6;
    uint32_t mods = 0;
    for (int i = 0; i < count - 1; i++) {
        int code = key_code(parts[i]);
        if (code < 0) return 7;
        if (code == KEY_LEFTCTRL) mods |= 4;
        else if (code == KEY_LEFTALT) mods |= 8;
        else if (code == KEY_LEFTSHIFT) mods |= 1;
        else if (code == KEY_LEFTMETA) mods |= 64;
        zwp_virtual_keyboard_v1_key(keyboard, timestamp++, (uint32_t)code, 1);
    }
    zwp_virtual_keyboard_v1_modifiers(keyboard, mods, 0, 0, 0);
    int main_code = key_code(parts[count - 1]);
    if (main_code < 0) return 8;
    zwp_virtual_keyboard_v1_key(keyboard, timestamp++, (uint32_t)main_code, 1);
    zwp_virtual_keyboard_v1_key(keyboard, timestamp++, (uint32_t)main_code, 0);
    for (int i = count - 2; i >= 0; i--)
        zwp_virtual_keyboard_v1_key(keyboard, timestamp++, (uint32_t)key_code(parts[i]), 0);
    zwp_virtual_keyboard_v1_modifiers(keyboard, 0, 0, 0, 0);
    wl_display_roundtrip(display);
    zwp_virtual_keyboard_v1_destroy(keyboard);
    zwp_virtual_keyboard_manager_v1_destroy(manager);
    wl_seat_destroy(seat);
    wl_registry_destroy(registry);
    wl_display_disconnect(display);
    return 0;
}
