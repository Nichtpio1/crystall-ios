using SkiaSharp;

namespace Crystall.Play;

/// <summary>What lies above the game: buttons, notes, numbers. Drawn anew only when something changed.</summary>
sealed class Overlay : IDisposable
{
    public sealed record Tool(string Icon, string Name, string Keys, Action Do);

    static readonly SKColor Panel = new(0x1B, 0x19, 0x1E, 0xF0), Over = new(0x3A, 0x36, 0x40), Text1 = new(0xF4, 0xF2, 0xF6), Text2 = new(0xA8, 0xA3, 0xAE), Accent = new(0x8B, 0x46, 0xC8), Red = new(0xFF, 0x69, 0x61);
    readonly SKTypeface _face = SKTypeface.FromFamilyName("Inter") ?? SKTypeface.Default;
    readonly SKFont _font, _small, _big;
    readonly SKPaint _paint = new() { IsAntialias = true };
    readonly List<(SKRect Area, Action Do)> _spots = [];
    SKBitmap? _bitmap;
    SKRect _bar;
    float _x = -1, _y = -1;
    int _hover = -1;

    public List<Tool> Tools = [];
    public bool ShowTools, Changed = true;
    public string? Middle, Note, Stats, Recording;
    public List<(string Name, Action Do)> Buttons = [];

    public Overlay()
    {
        (_font, _small, _big) = (new(_face, 14), new(_face, 12.5f), new(_face, 18));
        foreach (SKFont font in new[] { _font, _small, _big }) { font.Subpixel = true; font.Edging = SKFontEdging.Antialias; }
    }

    public bool OnTools => ShowTools && _bar.Contains(_x, _y);
    public bool OnSpot => _spots.Any(s => s.Area.Contains(_x, _y));

    public void Point(float x, float y)
    {
        (_x, _y) = (x, y);
        int hover = _spots.FindIndex(s => s.Area.Contains(x, y));
        if (hover != _hover) { _hover = hover; Changed = true; }
    }

    /// <summary>true: it was one of the buttons here.</summary>
    public bool Click()
    {
        int at = _spots.FindIndex(s => s.Area.Contains(_x, _y));
        if (at < 0) return OnTools;
        _spots[at].Do();
        return true;
    }

    public void Draw()
    {
        if (!Changed) return;
        Changed = false;
        Native.cr_size(out int width, out int height, out float scale);
        _spots.Clear();
        if (width < 1 || height < 1) return;
        if (!ShowTools && Middle is null && Note is null && Stats is null && Recording is null) { Native.cr_overlay(0, 0, 0); return; }
        if (_bitmap is null || _bitmap.Width != width || _bitmap.Height != height) { _bitmap?.Dispose(); _bitmap = new(new SKImageInfo(width, height, SKColorType.Bgra8888, SKAlphaType.Premul)); }
        using (var canvas = new SKCanvas(_bitmap))
        {
            canvas.Clear();
            canvas.Scale(scale);
            float w = width / scale, h = height / scale;
            if (Middle is not null) DrawMiddle(canvas, w, h, scale);
            if (Stats is not null) Pill(canvas, Stats, _small, 14, h - 14, 0, 1);
            if (Recording is not null) Pill(canvas, "●  " + Recording, _small, w - 14, 14, 1, 0, Red);
            if (Note is not null) Pill(canvas, Note, _font, w / 2, h - (Stats is null ? 24 : 56), .5f, 1);
            if (ShowTools) DrawTools(canvas, w, scale);
        }
        Native.cr_overlay(_bitmap.GetPixels(), width, height);
    }

    static float Long(SKFont font, string text) => font.MeasureText(font.Typeface.GetGlyphs(text));
    void Write(SKCanvas canvas, string text, float x, float middle, SKFont font, SKColor color)
    {
        _paint.Style = SKPaintStyle.Fill;
        _paint.Color = color;
        SKFontMetrics m = font.Metrics;
        canvas.DrawText(text, x, middle - (m.Ascent + m.Descent) / 2, font, _paint);
    }

    void Fill(SKCanvas canvas, SKRect area, float round, SKColor color) { _paint.Style = SKPaintStyle.Fill; _paint.Color = color; canvas.DrawRoundRect(area, round, round, _paint); }

    void Pill(SKCanvas canvas, string text, SKFont font, float x, float y, float alongX, float alongY, SKColor? color = null)
    {
        float room = canvas.LocalClipBounds.Width - 28, w = Math.Min(Long(font, text) + 26, room), h = font.Size + 17;
        var area = SKRect.Create(x - w * alongX, y - h * alongY, w, h);
        Fill(canvas, area, 7, Panel);
        canvas.Save();
        canvas.ClipRect(area);
        Write(canvas, text, area.Left + 13, area.MidY, font, color ?? Text1);
        canvas.Restore();
    }

    void Icon(SKCanvas canvas, string name, float x, float y, float size)
    {
        using SKPath path = SKPath.ParseSvgPathData(Icons.All[name]);
        canvas.Save();
        canvas.Translate(x, y);
        canvas.Scale(size / 24);
        (_paint.Style, _paint.Color, _paint.StrokeWidth, _paint.StrokeCap, _paint.StrokeJoin) = (SKPaintStyle.Stroke, Text1, 1.7f, SKStrokeCap.Round, SKStrokeJoin.Round);
        canvas.DrawPath(path, _paint);
        canvas.Restore();
    }

    void DrawTools(SKCanvas canvas, float w, float scale)
    {
        // Only the drawings where there is no room for the names
        float Wide(Tool t, bool named) => named ? 46 + Long(_font, t.Name) : 40;
        bool named = Tools.Sum(t => Wide(t, true)) + 34 < w;
        float all = Tools.Sum(t => Wide(t, named)) + 10, x = (w - all) / 2;
        var bar = SKRect.Create(x, 12, all, 44);
        _bar = new(bar.Left * scale, bar.Top * scale, bar.Right * scale, bar.Bottom * scale);
        Fill(canvas, bar, 9, Panel);
        x += 5;
        foreach (Tool tool in Tools)
        {
            float wide = Wide(tool, named);
            var area = SKRect.Create(x, 17, wide, 34);
            bool over = Spot(area, scale, tool.Do);
            if (over) Fill(canvas, area, 6, Over);
            Icon(canvas, tool.Icon, x + 11, area.MidY - 9, 18);
            if (named) Write(canvas, tool.Name, x + 36, area.MidY, _font, Text1);
            if (over) Pill(canvas, named ? tool.Keys : $"{tool.Name}  {tool.Keys}", _small, Math.Clamp(area.MidX, 90, Math.Max(90, w - 90)), 64, .5f, 0);
            x += wide;
        }
    }

    bool Spot(SKRect area, float scale, Action what)
    {
        var pixels = new SKRect(area.Left * scale, area.Top * scale, area.Right * scale, area.Bottom * scale);
        _spots.Add((pixels, what));
        return pixels.Contains(_x, _y);
    }

    void DrawMiddle(SKCanvas canvas, float w, float h, float scale)
    {
        var lines = new List<string>();
        string line = "";
        foreach (string word in Middle!.Split(' '))
        {
            string more = line.Length == 0 ? word : line + " " + word;
            if (line.Length > 0 && Long(_big, more) > Math.Min(520, w - 40)) { lines.Add(line); line = word; } else line = more;
        }
        lines.Add(line);
        float y = h / 2 - lines.Count * 13 - (Buttons.Count > 0 ? 26 : 0);
        foreach (string one in lines) { Write(canvas, one, (w - Long(_big, one)) / 2, y + 13, _big, Text1); y += 26; }
        if (Buttons.Count == 0) return;
        float all = Buttons.Sum(b => Long(_font, b.Name) + 36) + (Buttons.Count - 1) * 8, x = (w - all) / 2;
        for (int i = 0; i < Buttons.Count; i++)
        {
            var area = SKRect.Create(x, y + 18, Long(_font, Buttons[i].Name) + 36, 34);
            bool over = Spot(area, scale, Buttons[i].Do);
            Fill(canvas, area, 6, i == 0 ? over ? new(0x98, 0x55, 0xD3) : Accent : over ? Over : Panel);
            Write(canvas, Buttons[i].Name, x + 18, area.MidY, _font, Text1);
            x += area.Width + 8;
        }
    }

    public void Dispose() => _bitmap?.Dispose();
}
