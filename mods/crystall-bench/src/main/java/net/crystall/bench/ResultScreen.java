package net.crystall.bench;

import net.minecraft.client.gui.DrawContext;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.widget.ButtonWidget;
import net.minecraft.text.Text;

/** The list at the end. Each line can be taken as the new settings. */
final class ResultScreen extends Screen {
    private final Plan plan;
    private final Plan.Report report;
    private int top;
    private int row;
    private int left;
    private int width0;

    ResultScreen(Plan plan, Plan.Report report) {
        super(Text.literal(plan.word("title", "Benchmark")));
        this.plan = plan;
        this.report = report;
    }

    @Override
    protected void init() {
        int n = Math.max(1, this.report.results.size());
        this.width0 = Math.min(this.width - 20, 420);
        this.left = (this.width - this.width0) / 2;
        this.top = 44;
        this.row = Math.clamp((this.height - this.top - 34) / n, 14, 26);
        for (int i = 0; i < this.report.results.size(); i++) {
            Plan.Test test = this.plan.tests.get(i);
            if (test.id.equals("own")) {
                continue;
            }
            this.addDrawableChild(ButtonWidget.builder(Text.literal(this.plan.word("use", "Use")), b -> Bench.leave(test))
                .dimensions(this.left + this.width0 - 62, this.top + i * this.row, 62, Math.min(20, this.row - 1)).build());
        }
        this.addDrawableChild(ButtonWidget.builder(Text.literal(this.plan.word("keep", "Keep my settings")), b -> Bench.leave(null))
            .dimensions(this.width / 2 - 100, this.height - 26, 200, 20).build());
    }

    @Override
    public void render(DrawContext context, int mouseX, int mouseY, float delta) {
        super.render(context, mouseX, mouseY, delta);
        context.drawCenteredTextWithShadow(this.textRenderer, this.title, this.width / 2, 10, 0xFFFFFFFF);
        context.drawCenteredTextWithShadow(this.textRenderer, this.plan.word("hint", "FPS on average, and in the slowest moments"), this.width / 2, 24, 0xFFB8B4C8);
        double most = 1;
        for (Plan.Result r : this.report.results) {
            most = Math.max(most, r.fps);
        }
        int numbers = this.left + this.width0 - 68;
        int bar = this.width0 - 68 - 76;
        for (int i = 0; i < this.report.results.size(); i++) {
            Plan.Result r = this.report.results.get(i);
            int y = this.top + i * this.row;
            int h = Math.min(20, this.row - 1);
            int color = r.fps >= 50 ? 0xFF4CC27A : r.fps >= 30 ? 0xFFD9A93B : 0xFFD4574E;
            context.fill(this.left, y, this.left + bar, y + h, 0x60101018);
            context.fill(this.left, y, this.left + (int) (bar * r.fps / most), y + h, color & 0x00FFFFFF | 0x90000000);
            context.fill(this.left, y, this.left + 2, y + h, color);
            String name = this.textRenderer.trimToWidth(r.name, bar - 10);
            context.drawTextWithShadow(this.textRenderer, name, this.left + 6, y + (h - 8) / 2, 0xFFFFFFFF);
            String fps = Math.round(r.fps) + " / " + Math.round(r.low);
            context.drawTextWithShadow(this.textRenderer, fps, numbers - this.textRenderer.getWidth(fps), y + (h - 8) / 2, 0xFFFFFFFF);
        }
    }

    @Override
    public void close() {
        Bench.leave(null);
    }
}
