package net.kdt.pojavlaunch;

import java.io.File;
import java.io.IOException;
import java.net.*;

/**
 * This class loader is used as system class loader
 * as a workaround to modded libraries for Java 8
 * compatibility that safety casting to URLClassLoader:
 * ((URLClassLoader) ClassLoader.getSystemClassLoader())
 */
public class PojavClassLoader extends URLClassLoader {
    public PojavClassLoader(ClassLoader parent) {
        super(new URL[0], parent);
    }

    @Override
    public void addURL(URL url) {
        super.addURL(url);
        try {
            System.setProperty("java.class.path", System.getProperty("java.class.path") + ":" + new File(url.toURI()).getAbsolutePath());
        } catch (URISyntaxException e) {
            e.printStackTrace();
        }
    }

    /**
     * The versions before Infdev take the size of their window once, at the start, and it is written into the code:
     * 854 x 480 in LaunchWrapper (Classic), 1024 x 768 in the game itself (rd-). On a bigger screen the picture was
     * only a corner of it. Here they get the real size.
     */
    @Override
    protected Class<?> findClass(String name) throws ClassNotFoundException {
        boolean classic = name.equals("net.minecraft.launchwrapper.injector.AlphaVanillaTweakInjector");
        if (classic || name.equals("com.mojang.rubydung.RubyDung") || name.equals("com.mojang.minecraft.RubyDung")) {
            try {
                JarURLConnection jar = (JarURLConnection) findResource(name.replace('.', '/') + ".class").openConnection();
                String[] size = System.getProperty("cacio.managed.screensize").split("x");
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                byte[] part = new byte[8192];
                try (java.io.InputStream in = jar.getInputStream()) {
                    for (int n; (n = in.read(part)) > 0; ) out.write(part, 0, n);
                }
                byte[] code = resized(out.toByteArray(), classic ? 854 : 1024, classic ? 480 : 768, Integer.parseInt(size[0]), Integer.parseInt(size[1]));
                // Some of these files are signed, and all classes of a package need the same signature
                return defineClass(name, code, 0, code.length, new java.security.CodeSource(jar.getJarFileURL(), jar.getCertificates()));
            } catch (IOException | RuntimeException e) {
                e.printStackTrace(); // then with the old size
            }
        }
        return super.findClass(name);
    }

    // Two numbers after each other: "sipush width, sipush height"
    public static byte[] resized(byte[] code, int oldWidth, int oldHeight, int width, int height) {
        for (int i = 0; i + 5 < code.length; i++) {
            if (code[i] != 0x11 || code[i + 3] != 0x11 || (code[i + 1] & 255) << 8 != (oldWidth & 0xff00) || (code[i + 2] & 255) != (oldWidth & 255)
                    || (code[i + 4] & 255) << 8 != (oldHeight & 0xff00) || (code[i + 5] & 255) != (oldHeight & 255)) continue;
            code[i + 1] = (byte) (width >> 8);
            code[i + 2] = (byte) width;
            code[i + 4] = (byte) (height >> 8);
            code[i + 5] = (byte) height;
        }
        return code;
    }

    static URL getFileURL(File file) {
        try {
            file = file.getCanonicalFile();
        } catch (IOException e) {}

        try {
            return file.toURL();
        } catch (MalformedURLException e) {
            // Should never happen since we specify the protocol...
            throw new InternalError(e);
        }
    }

    /**
     * This class loader supports dynamic additions to the class path
     * at runtime.
     *
     * @see java.lang.instrument.Instrumentation#appendToSystemClassPathSearch
     */
    protected void appendToClassPathForInstrumentation(String path) {
        assert(Thread.holdsLock(this));

        // addURL is a no-op if path already contains the URL
        super.addURL(getFileURL(new File(path)));
    }
}