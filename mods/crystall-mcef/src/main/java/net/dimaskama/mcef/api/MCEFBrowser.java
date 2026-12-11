// API of MCEF Modern by DimasKama (LGPL-2.1, https://github.com/DimasKama/mcef-modern), kept with the
// same signatures so that mods built for MCEF Modern work with Crystall's iOS web views.
package net.dimaskama.mcef.api;

import com.mojang.blaze3d.textures.GpuTexture;
import com.mojang.blaze3d.textures.GpuTextureView;
import net.minecraft.client.gui.Click;
import net.minecraft.client.gui.cursor.Cursor;
import net.minecraft.client.input.CharInput;
import net.minecraft.client.input.KeyInput;
import org.cef.browser.CefBrowser;

public interface MCEFBrowser extends AutoCloseable {

    void resize(int width, int height);

    void setFocus(boolean focused);

    void onMouseClicked(Click click, boolean doubled);

    void onMouseReleased(Click click);

    void onMouseScrolled(int x, int y, double amount);

    void onMouseMoved(int x, int y);

    void onKeyPressed(KeyInput input);

    void onKeyReleased(KeyInput input);

    void onCharTyped(CharInput input);

    GpuTexture getTexture();

    GpuTextureView getTextureView();

    Cursor getCursorType();

    @Override
    void close();

    CefBrowser getCefBrowser();
}
