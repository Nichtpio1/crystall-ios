package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_hid_device_info {
    public int bus_type() { return 0; }
    public java.lang.String manufacturer_stringString() { return null; }
    public SDL_hid_device_info next() { return new SDL_hid_device_info(); }
    public java.lang.String pathString() { return null; }
    public short product_id() { return 0; }
    public java.lang.String product_stringString() { return null; }
    public java.lang.String serial_numberString() { return null; }
    public short usage() { return 0; }
    public short usage_page() { return 0; }
    public short vendor_id() { return 0; }
}
