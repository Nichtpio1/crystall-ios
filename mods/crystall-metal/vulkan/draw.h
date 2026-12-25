// The drawing thread: reads the commands and hands them to Vulkan. Part of engine.cpp.
#pragma once

enum Op {
    OP_BEGIN = 1, OP_END, OP_PIPELINE, OP_UNIFORM, OP_TEXTURE, OP_SCISSOR, OP_VB, OP_IB, OP_DRAWI, OP_DRAW, OP_CLEAR,
    OP_WRITE_BUF, OP_COPY_BUF, OP_WRITE_TEX, OP_TEX_TO_BUF, OP_TEX_TO_TEX, OP_PRESENT, OP_DELETE, OP_COMMIT, OP_BEGIN_MULTI,
    OP_MIPS, OP_CLEAR_FLOAT, OP_DISPATCH = 32
};
enum Kind { K_BUF = 1, K_TEX, K_VIEW, K_SAMP, K_PIPE, K_MEMORY, K_TEXEL, K_COMMANDS, K_SETS };

struct Garbage {
    uint64_t serial;
    int kind;
    uint64_t what;  // handles of Vulkan are this long on 32-bit devices too
};

static uint64_t cur = 1;
static std::deque<Garbage> &garbage = forever<std::deque<Garbage>>();
static VkCommandPool commandPool;
static std::vector<VkCommandBuffer> &freeCommands = forever<std::vector<VkCommandBuffer>>();
static VkCommandBuffer cbMain, cbPre;
static bool inPass = false;

static Mem *zeroes;
static View dummyFlat, dummyCube, dummyVolume, dummyDepth;
static Samp dummySampler, dummyCompare;

// What the open pass has set, so nothing is set twice
static struct {
    Tex *color[MAX_COLORS], *depth;
    int n;
    Formats formats;
    int level, w, h;
    VkPipeline pipeline;
    VkPipelineLayout layout;
    VkDescriptorSet set, vertices;
    uint32_t offsets[16];
    VkBuffer vb, ib;
    uint64_t vbOff;
    int ibType;
    bool zeroes;
    VkRect2D sc;
} es;

// What Minecraft asked for in this pass
static struct {
    View *color[MAX_COLORS], *depth;
    int n;
    Pipe *pipe;
    bool scissor;
    int sx, sy, sw, sh;
    Buf *vb, *ib;
    int ibType;
    bool texDirty;
    // Color attachments this pass covers completely: what was in them does not have to be read first.
    // The second ones have no alpha of their own, it has to become 1.
    int whole, wholeOne;
    // Since the last draw only the buffers changed
    bool clean;
    int changed[8], changes;
} ps;

static struct {
    uint64_t pass = 0;
    Buf *b = nullptr;
    uint64_t off = 0;
} uniforms[MAX_NAMES];
static struct {
    uint64_t pass = 0;
    View *v = nullptr;
    Samp *s = nullptr;
} textures[MAX_NAMES];
static uint64_t passNo = 1;

// ---------------------------------------------------------------- commands

static VkCommandBuffer newCommands() {
    VkCommandBuffer c = VK_NULL_HANDLE;
    if (freeCommands.empty()) {
        VkCommandBufferAllocateInfo i = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
        i.commandPool = commandPool;
        i.commandBufferCount = 1;
        check(vkAllocateCommandBuffers(dev, &i, &c), "commands");
    } else {
        c = freeCommands.back();
        freeCommands.pop_back();
        vkResetCommandBuffer(c, 0);
    }
    VkCommandBufferBeginInfo b = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    b.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    vkBeginCommandBuffer(c, &b);
    return c;
}

static VkCommandBuffer mainCommands() {
    if (!cbMain) cbMain = newCommands();
    return cbMain;
}

// Uploads that nothing in this frame has looked at yet run before the frame: the render pass can stay open
static VkCommandBuffer preCommands() {
    if (!cbPre) cbPre = newCommands();
    return cbPre;
}

static void endRender() {
    if (!inPass) return;
    vkCmdEndRenderPass(cbMain);
    inPass = false;
}

static const VkPipelineStageFlags SHADERS = VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
static const VkPipelineStageFlags EVERYTHING = VK_PIPELINE_STAGE_VERTEX_INPUT_BIT | SHADERS | VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT;
static const VkAccessFlags WRITES = VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT |
                                    VK_ACCESS_TRANSFER_WRITE_BIT;

static void memoryBarrier(VkCommandBuffer c, VkPipelineStageFlags from, VkAccessFlags fromAccess, VkPipelineStageFlags to, VkAccessFlags toAccess) {
    VkMemoryBarrier m = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, nullptr, fromAccess, toAccess};
    vkCmdPipelineBarrier(c, from, to, 0, 1, &m, 0, nullptr, 0, nullptr);
}

// ---- buffers that are written by the graphics chip

static bool copiedMain = false, copiedPre = false;

static void beforeCopy(bool pre) {
    if (!pre) endRender();
    memoryBarrier(pre ? preCommands() : mainCommands(), EVERYTHING, VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_TRANSFER_WRITE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_TRANSFER_WRITE_BIT);
    (pre ? copiedPre : copiedMain) = true;
}

static void afterCopies(VkCommandBuffer c, bool &copied) {
    if (!copied) return;
    copied = false;
    memoryBarrier(c, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_WRITE_BIT, EVERYTHING | VK_PIPELINE_STAGE_HOST_BIT,
                  VK_ACCESS_VERTEX_ATTRIBUTE_READ_BIT | VK_ACCESS_INDEX_READ_BIT | VK_ACCESS_UNIFORM_READ_BIT | VK_ACCESS_SHADER_READ_BIT |
                      VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_HOST_READ_BIT);
}

// ---- textures: which way their pixels lie, and who has to wait for whom

static bool needs(Tex *t, int base, int levels, VkImageLayout layout, VkPipelineStageFlags stage, bool write) {
    for (int l = base; l < base + levels; l++) {
        const State &s = t->state[l];
        if (write || s.layout != layout || (stage & ~s.read)) return true;
    }
    return false;
}

static void use(VkCommandBuffer c, Tex *t, int base, int levels, VkImageLayout layout, VkPipelineStageFlags stage, VkAccessFlags access) {
    bool write = access & WRITES;
    if (!needs(t, base, levels, layout, stage, write)) return;
    VkImageMemoryBarrier b[16];
    uint32_t n = 0;
    VkPipelineStageFlags from = 0;
    State before;
    for (int l = base; l < base + levels; l++) {
        State &s = t->state[l];
        if (n && s == before) {
            b[n - 1].subresourceRange.levelCount++;
        } else {
            before = s;
            b[n] = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
            b[n].srcAccessMask = s.access;
            b[n].dstAccessMask = access;
            b[n].oldLayout = s.layout;
            b[n].newLayout = layout;
            b[n].srcQueueFamilyIndex = b[n].dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
            b[n].image = t->i;
            b[n].subresourceRange = {(VkImageAspectFlags)(t->depth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT), (uint32_t)l, 1, 0, VK_REMAINING_ARRAY_LAYERS};
            n++;
        }
        from |= s.written | s.read;
        if (write) {
            s.written = stage;
            s.access = access & WRITES;
            s.read = 0;
        } else {
            s.read = s.layout == layout ? s.read | stage : stage;
        }
        s.layout = layout;
    }
    vkCmdPipelineBarrier(c, from ? from : VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, stage, 0, 0, nullptr, 0, nullptr, n, b);
}

static const VkImageLayout READ = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;

static VkImageAspectFlags aspect(Tex *t) { return t->depth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT; }

static VkImageView makeView(Tex *t, int base, int levels, bool attachment) {
    VkImageViewCreateInfo i = {VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
    i.image = t->i;
    i.viewType = attachment || t->shape == cv::Slot::FLAT ? VK_IMAGE_VIEW_TYPE_2D : t->shape == cv::Slot::CUBE ? VK_IMAGE_VIEW_TYPE_CUBE : VK_IMAGE_VIEW_TYPE_3D;
    i.format = t->f;
    i.subresourceRange = {aspect(t), (uint32_t)base, (uint32_t)levels, 0, i.viewType == VK_IMAGE_VIEW_TYPE_CUBE ? 6u : 1u};
    VkImageView v = VK_NULL_HANDLE;
    check(vkCreateImageView(dev, &i, nullptr, &v), "view of a texture");
    return v;
}

static VkImageView attachment(Tex *t, int level) {
    if ((int)t->attach.size() <= level) t->attach.resize(level + 1, VK_NULL_HANDLE);
    if (!t->attach[level]) t->attach[level] = makeView(t, level, 1, true);
    return t->attach[level];
}

struct Hash {
    size_t operator()(const std::vector<uint64_t> &v) const {
        uint64_t h = 14695981039346656037ull;
        for (uint64_t x : v) h = (h ^ x) * 0x9e3779b97f4a7c15ull, h ^= h >> 32;
        return (size_t)h;
    }
};
static std::unordered_map<std::vector<uint64_t>, VkFramebuffer, Hash> &framebuffers = forever<std::unordered_map<std::vector<uint64_t>, VkFramebuffer, Hash>>();

static void destroyTex(Tex *t) {
    for (VkImageView v : t->attach) {
        if (!v) continue;
        for (auto it = framebuffers.begin(); it != framebuffers.end();) {
            if (std::find(it->first.begin() + 3, it->first.end(), (uint64_t)v) != it->first.end()) {
                vkDestroyFramebuffer(dev, it->second, nullptr);
                it = framebuffers.erase(it);
            } else {
                ++it;
            }
        }
        vkDestroyImageView(dev, v, nullptr);
    }
    if (t->a) vmaDestroyImage(vma, t->i, t->a);
    delete t;
}

// ---- passes

static void beginRender(Tex *const *colors, int n, int level, Tex *depth, int whole = 0, int wholeOne = 0) {
    endRender();
    VkCommandBuffer c = mainCommands();
    afterCopies(c, copiedMain);
    Formats f;
    f.n = n;
    uint32_t load = 0;
    VkClearValue clears[MAX_COLORS + 1] = {};
    std::vector<uint64_t> key(3);
    std::vector<VkImageView> views;
    Tex *any = depth;
    for (int i = 0; i < n; i++) {
        Tex *t = colors[i];
        if (!t) continue;
        if (any == depth) any = t;
        f.color[i] = t->f;
        int op = 0;
        VkClearValue &v = clears[views.size()];
        if ((whole | wholeOne) >> i & 1) {
            // Loading the old picture from memory is the most expensive part of a pass on the chips of phones
            op = wholeOne >> i & 1 ? 1 : 2;
            v.color.float32[3] = 1;
            if (level == 0) t->clearPending = false;
        } else if (t->clearPending && level == 0) {
            op = 1;
            memcpy(v.color.float32, t->cc, 16);
            t->clearPending = false;
        }
        load |= op << i * 2;
        use(c, t, level, 1, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
            VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT);
        views.push_back(attachment(t, level));
        t->lastUse = cur;
    }
    if (depth) {
        f.depth = depth->f;
        if (depth->clearPending) {
            load |= 1 << MAX_COLORS * 2;
            clears[views.size()].depthStencil = {depth->cd, 0};
            depth->clearPending = false;
        }
        use(c, depth, n ? std::min(level, depth->mips - 1) : 0, 1, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
            VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT,
            VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT | VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT);
        views.push_back(attachment(depth, n ? std::min(level, depth->mips - 1) : 0));
        depth->lastUse = cur;
    }
    f.finish();
    es = {};
    for (int i = 0; i < n; i++) es.color[i] = colors[i];
    es.n = n;
    es.formats = f;
    es.depth = depth;
    es.level = level;
    es.w = std::max(1, any->w >> level);
    es.h = std::max(1, any->h >> level);

    VkRenderPass pass = renderPass(f, load);
    key[0] = f.key;
    key[1] = es.w;
    key[2] = es.h;
    for (VkImageView v : views) key.push_back((uint64_t)v);
    VkFramebuffer &fb = framebuffers[key];
    if (!fb) {
        VkFramebufferCreateInfo i = {VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
        i.renderPass = pass;
        i.attachmentCount = (uint32_t)views.size();
        i.pAttachments = views.data();
        i.width = es.w;
        i.height = es.h;
        i.layers = 1;
        check(vkCreateFramebuffer(dev, &i, nullptr, &fb), "framebuffer");
    }
    es.sc = {{0, 0}, {(uint32_t)es.w, (uint32_t)es.h}};
    VkRenderPassBeginInfo b = {VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
    b.renderPass = pass;
    b.framebuffer = fb;
    b.renderArea = es.sc;
    b.clearValueCount = (uint32_t)views.size();
    b.pClearValues = clears;
    vkCmdBeginRenderPass(c, &b, VK_SUBPASS_CONTENTS_INLINE);
    inPass = true;
    VkViewport vp = {0, 0, (float)es.w, (float)es.h, 0, 1};
    vkCmdSetViewport(c, 0, 1, &vp);
    vkCmdSetScissor(c, 0, 1, &es.sc);
}

static void flushClear(Tex *t) {
    if (!t->clearPending) return;
    beginRender(&t, t->depth ? 0 : 1, 0, t->depth ? t : nullptr);
    endRender();
}

static VkRect2D inside(int x, int y, int w, int h) {
    int x1 = std::min(std::max(x, 0), es.w), y1 = std::min(std::max(y, 0), es.h);
    int x2 = std::min(std::max(x + w, x1), es.w), y2 = std::min(std::max(y + h, y1), es.h);
    return {{x1, y1}, {(uint32_t)(x2 - x1), (uint32_t)(y2 - y1)}};
}

// Clearing a part of the picture, or while drawing
static void clearQuad(const float *color, const float *depth, int x, int y, int w, int h) {
    VkClearRect r = {inside(x, y, w, h), 0, 1};
    if (!r.rect.extent.width || !r.rect.extent.height) return;
    VkClearAttachment a[2] = {};
    uint32_t n = 0;
    if (color && es.n) {
        a[n].aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        memcpy(a[n++].clearValue.color.float32, color, 16);
    }
    if (depth && es.depth) {
        a[n].aspectMask = VK_IMAGE_ASPECT_DEPTH_BIT;
        a[n++].clearValue.depthStencil.depth = *depth;
    }
    if (n) vkCmdClearAttachments(cbMain, n, a, 1, &r);
}

static void ensureRender() {
    Tex *colors[MAX_COLORS], *c = nullptr, *d = ps.depth ? ps.depth->tex : nullptr;
    bool same = inPass && es.n == ps.n && (!d || es.depth == d), clear = false;
    for (int i = 0; i < ps.n; i++) {
        c = colors[i] = ps.color[i] ? ps.color[i]->tex : nullptr;
        same = same && es.color[i] == c;
        clear = clear || (c && c->clearPending);
    }
    int level = ps.n && ps.color[0] ? ps.color[0]->base : 0;
    if (same && es.level == level && !((ps.n != 1 || !c) && (clear || (d && d->clearPending)))) {
        ps.whole = ps.wholeOne = 0;
        if (ps.n != 1 || !c) return;
        bool cc = c->clearPending, cd = d && d->clearPending;
        if (cc || cd) {
            clearQuad(cc ? c->cc : nullptr, cd ? &d->cd : nullptr, 0, 0, es.w, es.h);
            c->clearPending = false;
            if (d) d->clearPending = false;
        }
        return;
    }
    beginRender(colors, ps.n, level, d, ps.whole, ps.wholeOne);
    ps.whole = ps.wholeOne = 0;  // if it has to start again, it goes on with what is drawn
}

// ---------------------------------------------------------------- what the shaders read

static std::unordered_map<std::vector<uint64_t>, VkDescriptorSet, Hash> &sets = forever<std::unordered_map<std::vector<uint64_t>, VkDescriptorSet, Hash>>();
static std::vector<VkDescriptorPool> &freePools = forever<std::vector<VkDescriptorPool>>();
static VkDescriptorPool setPool, vertexPool;

static VkDescriptorPool newPool(bool vertices) {
    VkDescriptorPoolSize s[] = {{VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, 2048}, {VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 256}, {VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 4096},
                                {VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER, 512}, {VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, 64}, {VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 64}};
    if (vertices) s[5].descriptorCount = 2048;
    VkDescriptorPoolCreateInfo i = {VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
    i.flags = vertices ? VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT : 0;
    i.maxSets = vertices ? 2048 : 512;
    i.poolSizeCount = vertices ? 1 : 6;
    i.pPoolSizes = vertices ? s + 5 : s;
    VkDescriptorPool p = VK_NULL_HANDLE;
    check(vkCreateDescriptorPool(dev, &i, nullptr, &p), "pool of sets");
    return p;
}

static VkDescriptorSet newSet(VkDescriptorSetLayout layout) {
    VkDescriptorSetAllocateInfo i = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
    i.descriptorSetCount = 1;
    i.pSetLayouts = &layout;
    VkDescriptorSet s = VK_NULL_HANDLE;
    for (int round = 0; round < 2; round++) {
        if (setPool) {
            i.descriptorPool = setPool;
            if (vkAllocateDescriptorSets(dev, &i, &s) == VK_SUCCESS) return s;
            garbage.push_back({cur, K_SETS, (uint64_t)setPool});
        }
        if (freePools.empty()) {
            setPool = newPool(false);
        } else {
            setPool = freePools.back();
            freePools.pop_back();
        }
    }
    check(VK_ERROR_OUT_OF_POOL_MEMORY, "set");
    return VK_NULL_HANDLE;
}

static VkDescriptorSet verticesOf(Mem *m) {
    if (m->vertices) return m->vertices;
    VkDescriptorSetAllocateInfo i = {VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
    i.descriptorSetCount = 1;
    i.pSetLayouts = &verticesLayout;
    for (int round = 0; round < 2 && !m->vertices; round++) {
        if (!vertexPool || round) vertexPool = newPool(true);
        i.descriptorPool = vertexPool;
        if (vkAllocateDescriptorSets(dev, &i, &m->vertices) != VK_SUCCESS) m->vertices = VK_NULL_HANDLE;
    }
    if (!m->vertices) return m->vertices;
    m->verticesPool = vertexPool;
    VkDescriptorBufferInfo b = {m->b, 0, std::min<uint64_t>(m->cap, props.limits.maxStorageBufferRange)};
    VkWriteDescriptorSet w = {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
    w.dstSet = m->vertices;
    w.descriptorCount = 1;
    w.descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    w.pBufferInfo = &b;
    vkUpdateDescriptorSets(dev, 1, &w, 0, nullptr);
    return m->vertices;
}

static void dropTexel(Buf *b) {
    // The GPU may still read through these
    for (auto &x : b->texel) garbage.push_back({cur, K_TEXEL, (uint64_t)x.second});
    b->texel.clear();
}

static VkBufferView texelView(Buf *b, int format, uint64_t off) {
    if (b->texel.size() > 64) dropTexel(b);
    VkBufferView &v = b->texel[off << 10 | format];
    if (!v) {
        Pixel p = pixelFormat(format);
        VkBufferViewCreateInfo i = {VK_STRUCTURE_TYPE_BUFFER_VIEW_CREATE_INFO};
        i.buffer = b->m->b;
        i.format = p.format;
        i.offset = off / props.limits.minTexelBufferOffsetAlignment * props.limits.minTexelBufferOffsetAlignment;
        i.range = std::min<uint64_t>((b->m->cap - i.offset) / p.bytes, props.limits.maxTexelBufferElements) * p.bytes;
        check(vkCreateBufferView(dev, &i, nullptr, &v), "view of a buffer");
    }
    return v;
}

// A picture cannot be read while it is drawn into
static bool drawnInto(View *v) {
    for (int i = 0; i < ps.n; i++) {
        View *c = ps.color[i];
        if (c && c->tex == v->tex && c->base >= v->base && c->base < v->base + v->levels) return true;
    }
    return ps.depth && ps.depth->tex == v->tex;
}

static View *dummyFor(const Bind &b) {
    return b.shape == cv::Slot::CUBE ? &dummyCube : b.shape == cv::Slot::VOLUME ? &dummyVolume : b.compare ? &dummyDepth : &dummyFlat;
}

static View *textureFor(const Bind &b) {
    View *v = textures[b.name].pass == passNo ? textures[b.name].v : nullptr;
    if (!v || v->tex->shape != b.shape || (b.compare && !v->tex->depth) || drawnInto(v)) return dummyFor(b);
    return v;
}

// Brings a texture into the state shaders can read. True: the open pass had to end for it
static bool readable(View *v, VkPipelineStageFlags stage) {
    Tex *t = v->tex;
    bool ended = false;
    if (t->clearPending) {
        flushClear(t);
        ended = true;
    }
    if (!needs(t, v->base, v->levels, READ, stage, false)) return ended;
    if (t->lastUse != cur) {
        use(preCommands(), t, v->base, v->levels, READ, stage, VK_ACCESS_SHADER_READ_BIT);
        return ended;
    }
    endRender();
    use(mainCommands(), t, v->base, v->levels, READ, stage, VK_ACCESS_SHADER_READ_BIT);
    return true;
}

static VkPipelineStageFlags stagesOf(const Bind &b) {
    return (b.stages & VK_SHADER_STAGE_VERTEX_BIT ? VK_PIPELINE_STAGE_VERTEX_SHADER_BIT : 0) |
           (b.stages & VK_SHADER_STAGE_FRAGMENT_BIT ? VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT : 0) |
           (b.stages & VK_SHADER_STAGE_COMPUTE_BIT ? VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT : 0);
}

// The set with everything a pipeline reads, and where in the uniform buffers it starts
static VkDescriptorSet setFor(Pipe *p, uint32_t *offsets) {
    static std::vector<uint64_t> key;
    VkDescriptorBufferInfo buffers[MAX_SLOTS];
    VkDescriptorImageInfo images[MAX_SLOTS];
    VkBufferView texels[MAX_SLOTS];
    key.assign(1, (uint64_t)p->setLayout);
    size_t n = std::min<size_t>(p->binds.size(), MAX_SLOTS);
    for (size_t i = 0; i < n; i++) {
        const Bind &b = p->binds[i];
        if (b.kind == cv::Slot::TEXTURE || b.kind == cv::Slot::IMAGE) {
            View *v = textureFor(b);
            Samp *s = textures[b.name].pass == passNo && v == textures[b.name].v ? textures[b.name].s : nullptr;
            if (!s || s->compare != b.compare) s = b.compare ? &dummyCompare : &dummySampler;
            v->tex->lastUse = cur;
            bool written = b.kind == cv::Slot::IMAGE;
            images[i] = {written ? VK_NULL_HANDLE : v->tex->linear ? s->s : s->nearest, v->v, written ? VK_IMAGE_LAYOUT_GENERAL : READ};
            key.push_back((uint64_t)images[i].sampler);
            key.push_back((uint64_t)images[i].imageView);
            continue;
        }
        Buf *u = uniforms[b.name].pass == passNo ? uniforms[b.name].b : nullptr;
        uint64_t off = u ? uniforms[b.name].off : 0;
        if (u) u->lastUse = cur;
        if (b.kind == cv::Slot::TEXEL) {
            static Buf nothing = {zeroes, 65536, 0};
            texels[i] = texelView(u ? u : &nothing, b.texelFormat ? b.texelFormat : 70, off);
            key.push_back((uint64_t)texels[i]);
            continue;
        }
        Mem *m = u ? u->m : zeroes;
        if (off >= m->cap) m = zeroes, off = 0;
        uint64_t range = std::min<uint64_t>(b.size, m->cap - off);
        buffers[i] = {m->b, b.dynamic >= 0 ? 0 : off, range};
        if (b.dynamic >= 0) offsets[b.dynamic] = (uint32_t)off;
        key.push_back((uint64_t)m->b);
        key.push_back(buffers[i].offset << 24 | range);
    }
    VkDescriptorSet &set = sets[key];
    if (set) return set;
    set = newSet(p->setLayout);
    if (!set) return set;
    VkWriteDescriptorSet w[MAX_SLOTS];
    for (size_t i = 0; i < n; i++) {
        const Bind &b = p->binds[i];
        w[i] = {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
        w[i].dstSet = set;
        w[i].dstBinding = b.binding;
        w[i].descriptorCount = 1;
        w[i].descriptorType = typeOf(b);
        w[i].pBufferInfo = &buffers[i];
        w[i].pImageInfo = &images[i];
        w[i].pTexelBufferView = &texels[i];
    }
    if (n) vkUpdateDescriptorSets(dev, (uint32_t)n, w, 0, nullptr);
    return set;
}

// ---------------------------------------------------------------- drawing

static void bindVertices() {
    if (!ps.vb) return;
    ps.vb->lastUse = cur;
    if (es.vb == ps.vb->m->b) return;
    es.vb = ps.vb->m->b;
    VkDeviceSize zero = 0;
    vkCmdBindVertexBuffers(cbMain, 0, 1, &es.vb, &zero);
}

// The world is thousands of draws that differ only in their buffers
static bool prepareSame() {
    if (!ps.clean || !inPass || !ps.vb) return false;
    Pipe *p = ps.pipe;
    if (ps.changes) {
        uint32_t offsets[16];
        memcpy(offsets, es.offsets, sizeof offsets);
        for (int i = 0; i < ps.changes; i++) {
            for (auto &b : p->binds) {
                if (b.name != ps.changed[i] || b.kind == cv::Slot::TEXTURE || b.kind == cv::Slot::IMAGE) continue;
                // The same buffer at another place costs next to nothing; anything else goes the long way
                Buf *u = uniforms[b.name].b;
                if (b.dynamic < 0 || !u || uniforms[b.name].off + b.size > u->m->cap) return false;
                u->lastUse = cur;
                offsets[b.dynamic] = (uint32_t)uniforms[b.name].off;
            }
        }
        if (memcmp(offsets, es.offsets, sizeof offsets)) {
            memcpy(es.offsets, offsets, sizeof offsets);
            vkCmdBindDescriptorSets(cbMain, VK_PIPELINE_BIND_POINT_GRAPHICS, p->layout, 0, 1, &es.set, p->dynamics, es.offsets);
        }
        ps.changes = 0;
    }
    bindVertices();
    if (p->vertices) {
        VkDescriptorSet v = verticesOf(ps.vb->m);
        if (v != es.vertices) {
            es.vertices = v;
            vkCmdBindDescriptorSets(cbMain, VK_PIPELINE_BIND_POINT_GRAPHICS, p->layout, 1, 1, &v, 0, nullptr);
        }
    }
    return true;
}

static bool prepare() {
    if (prepareSame()) return true;
    ps.clean = false;
    Pipe *p = ps.pipe;
    bool any = ps.depth;
    for (int i = 0; i < ps.n; i++) any = any || ps.color[i];
    if (!p || p->compute || !any || !waitReady(p)) return false;
    if (ps.scissor && (ps.sw <= 0 || ps.sh <= 0)) return false;
    if (ps.texDirty || !inPass) {
        for (auto &b : p->binds) {
            if (b.kind == cv::Slot::TEXTURE) readable(textureFor(b), stagesOf(b));
        }
        ps.texDirty = false;
    }
    ensureRender();
    bool depthOn = ps.depth != nullptr;
    uint64_t key = es.formats.key | (uint64_t)depthOn << 63;
    if (!p->last || p->lastKey != key) {
        p->last = variant(p, es.formats, depthOn);
        p->lastKey = key;
    }
    if (!p->last) return false;
    if (es.pipeline != p->last) {
        es.pipeline = p->last;
        vkCmdBindPipeline(cbMain, VK_PIPELINE_BIND_POINT_GRAPHICS, p->last);
    }
    VkRect2D sc = ps.scissor ? inside(ps.sx, ps.sy, ps.sw, ps.sh) : inside(0, 0, es.w, es.h);
    if (!sc.extent.width || !sc.extent.height) return false;
    if (memcmp(&sc, &es.sc, sizeof sc)) {
        es.sc = sc;
        vkCmdSetScissor(cbMain, 0, 1, &sc);
    }
    uint32_t offsets[16] = {0};
    VkDescriptorSet set = setFor(p, offsets);
    if (!set) return false;
    if (es.layout != p->layout) es.vertices = VK_NULL_HANDLE;
    if (es.layout != p->layout || es.set != set || memcmp(offsets, es.offsets, sizeof offsets)) {
        es.layout = p->layout;
        es.set = set;
        memcpy(es.offsets, offsets, sizeof offsets);
        vkCmdBindDescriptorSets(cbMain, VK_PIPELINE_BIND_POINT_GRAPHICS, p->layout, 0, 1, &set, p->dynamics, offsets);
    }
    if (p->vertices) {
        VkDescriptorSet v = verticesOf(ps.vb ? ps.vb->m : zeroes);
        if (v != es.vertices) {
            es.vertices = v;
            vkCmdBindDescriptorSets(cbMain, VK_PIPELINE_BIND_POINT_GRAPHICS, p->layout, 1, 1, &v, 0, nullptr);
        }
    }
    if (!es.zeroes) {
        // Pipelines without vertices of their own find zeros too
        VkBuffer z[2] = {zeroes->b, zeroes->b};
        VkDeviceSize o[2] = {0, 0};
        vkCmdBindVertexBuffers(cbMain, 0, 2, z, o);
        es.zeroes = true;
    }
    bindVertices();
    ps.clean = true;
    ps.changes = 0;
    return true;
}

static void draw(int first, int count, int instances) {
    if (count <= 0 || (ps.pipe && ps.pipe->mode == MODE_FAN && count < 3) || !prepare()) return;
    vkCmdDraw(cbMain, count, instances, first, 0);
}

static void drawIndexed(int baseVertex, int firstIndex, int count, int instances) {
    if (count <= 0 || !ps.ib || !ps.pipe) return;
    if (ps.pipe->mode == MODE_FAN) {
        // Minecraft's indices for fans just count up
        draw(baseVertex + firstIndex, count, instances);
        return;
    }
    if (!prepare()) return;
    ps.ib->lastUse = cur;
    if (es.ib != ps.ib->m->b || es.ibType != ps.ibType) {
        es.ib = ps.ib->m->b;
        es.ibType = ps.ibType;
        vkCmdBindIndexBuffer(cbMain, es.ib, 0, ps.ibType == 1 ? VK_INDEX_TYPE_UINT32 : VK_INDEX_TYPE_UINT16);
    }
    vkCmdDrawIndexed(cbMain, count, instances, firstIndex, baseVertex, 0);
}

// A compute shader with the textures and uniforms of this pass
static void dispatch(int x, int y, int z) {
    Pipe *p = ps.pipe;
    if (!p || !p->compute || !waitReady(p) || x <= 0 || y <= 0 || z <= 0) return;
    endRender();
    for (auto &b : p->binds) {
        if (b.kind == cv::Slot::TEXTURE) readable(textureFor(b), VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT);
        if (b.kind != cv::Slot::IMAGE) continue;
        View *v = textures[b.name].pass == passNo ? textures[b.name].v : nullptr;
        if (!v) return;
        flushClear(v->tex);
        use(mainCommands(), v->tex, v->base, v->levels, VK_IMAGE_LAYOUT_GENERAL, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
            VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT);
    }
    VkCommandBuffer c = mainCommands();
    afterCopies(c, copiedMain);
    uint32_t offsets[16] = {0};
    VkDescriptorSet set = setFor(p, offsets);
    if (!set) return;
    vkCmdBindPipeline(c, VK_PIPELINE_BIND_POINT_COMPUTE, p->last);
    vkCmdBindDescriptorSets(c, VK_PIPELINE_BIND_POINT_COMPUTE, p->layout, 0, 1, &set, p->dynamics, offsets);
    vkCmdDispatch(c, x, y, z);
}

// ---------------------------------------------------------------- copies

static void writeBuffer(Buf *dst, uint64_t dstOff, Buf *src, uint64_t srcOff, uint64_t len) {
    if (std::max(dst->lastUse, dst->lastUpload) <= completed.load(std::memory_order_acquire)) {
        memcpy(dst->m->p + dstOff, src->m->p + srcOff, len);  // the GPU is not using it
        return;
    }
    if (dstOff == 0 && len == dst->size && !(dst->usage & (USE_READ | USE_WRITE))) {
        // Overwritten as a whole: new memory for the new content, the GPU keeps reading the old one
        Mem *m = takeMemory(dst->m->cap, dst->m->read);
        if (m) {
            garbage.push_back({cur, K_MEMORY, (uint64_t)(uintptr_t)dst->m});
            dropTexel(dst);
            dst->m = m;
            dst->lastUse = dst->lastUpload = 0;
            memcpy(m->p, src->m->p + srcOff, len);
            return;
        }
    }
    bool pre = dst->lastUse != cur;
    if (!pre || !copiedPre || dst->lastUpload == cur) beforeCopy(pre);
    VkBufferCopy r = {srcOff, dstOff, len};
    vkCmdCopyBuffer(pre ? cbPre : cbMain, src->m->b, dst->m->b, 1, &r);
    (pre ? dst->lastUpload : dst->lastUse) = cur;
}

static void writeTexture(Tex *t, Buf *src, uint64_t off, int level, int layer, int x, int y, int w, int h, uint64_t row) {
    if (w <= 0 || h <= 0 || level >= t->mips || t->other) return;
    flushClear(t);
    bool pre = t->lastUse != cur;
    if (!pre) endRender();
    VkCommandBuffer c = pre ? preCommands() : mainCommands();
    use(c, t, level, 1, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_WRITE_BIT);
    VkBufferImageCopy r = {};
    r.bufferOffset = off;
    r.bufferRowLength = (uint32_t)(row / t->bpp);
    r.bufferImageHeight = h;
    r.imageSubresource = {aspect(t), (uint32_t)level, (uint32_t)layer, 1};
    r.imageOffset = {x, y, 0};
    r.imageExtent = {(uint32_t)w, (uint32_t)h, (uint32_t)(t->shape == cv::Slot::VOLUME ? t->layers : 1)};  // always all of a volume
    vkCmdCopyBufferToImage(c, src->m->b, t->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &r);
}

static void mips(Tex *t) {
    flushClear(t);
    endRender();
    VkCommandBuffer c = mainCommands();
    for (int l = 1; l < t->mips; l++) {
        use(c, t, l - 1, 1, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_READ_BIT);
        use(c, t, l, 1, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_WRITE_BIT);
        VkImageBlit b = {};
        b.srcSubresource = {aspect(t), (uint32_t)l - 1, 0, (uint32_t)(t->shape == cv::Slot::CUBE ? 6 : 1)};
        b.dstSubresource = b.srcSubresource;
        b.dstSubresource.mipLevel = l;
        b.srcOffsets[1] = {std::max(1, t->w >> (l - 1)), std::max(1, t->h >> (l - 1)), 1};
        b.dstOffsets[1] = {std::max(1, t->w >> l), std::max(1, t->h >> l), 1};
        vkCmdBlitImage(c, t->i, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, t->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &b,
                       t->linear && !t->depth ? VK_FILTER_LINEAR : VK_FILTER_NEAREST);
    }
    t->lastUse = cur;
}

// ---------------------------------------------------------------- the window

static VkSurfaceKHR surface;
static VkSwapchainKHR chain;
static std::vector<View *> &screens = forever<std::vector<View *>>();  // the pictures of the window
static std::vector<VkSemaphore> &drawn = forever<std::vector<VkSemaphore>>();
static VkSemaphore arrived[8];
static uint64_t arrivals = 0;
static int screen = -1, chainW, chainH, windowW, windowH;
static std::atomic<bool> vsyncOn{true}, chainOld{false};
static void **windowPlace;  // where Crystall keeps the window; it changes when the game was in the background
static void *window;
static Pipe *presentPipe;
static int pictureName;

static void dropChain() {
    vkDeviceWaitIdle(dev);
    for (View *v : screens) {
        destroyTex(v->tex);
        delete v;
    }
    screens.clear();
    for (VkSemaphore s : drawn) vkDestroySemaphore(dev, s, nullptr);
    drawn.clear();
    if (chain) vkDestroySwapchainKHR(dev, chain, nullptr);
    chain = VK_NULL_HANDLE;
}

static void makeChain(int w, int h) {
    dropChain();
    chainOld = false;
#ifdef __ANDROID__
    void *wanted = windowPlace ? *windowPlace : window;
    if (surface && wanted != window) {
        vkDestroySurfaceKHR(instance, surface, nullptr);
        surface = VK_NULL_HANDLE;
    }
    window = wanted;
    if (!surface && wanted) {
        auto create = (PFN_vkCreateAndroidSurfaceKHR)vkGetInstanceProcAddr(instance, "vkCreateAndroidSurfaceKHR");
        VkAndroidSurfaceCreateInfoKHR i = {VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR};
        i.window = (ANativeWindow *)wanted;
        VkResult r = create ? create(instance, &i, nullptr, &surface) : VK_ERROR_EXTENSION_NOT_PRESENT;
        check(r, "surface");
        if (r != VK_SUCCESS) surface = VK_NULL_HANDLE;
    }
#endif
#ifndef __ANDROID__
    if (!surface) {
        auto create = (PFN_vkCreateHeadlessSurfaceEXT)vkGetInstanceProcAddr(instance, "vkCreateHeadlessSurfaceEXT");
        VkHeadlessSurfaceCreateInfoEXT i = {VK_STRUCTURE_TYPE_HEADLESS_SURFACE_CREATE_INFO_EXT};
        if (create) check(create(instance, &i, nullptr, &surface), "surface");
    }
#endif
    if (!surface) return;
    VkBool32 can = VK_FALSE;
    vkGetPhysicalDeviceSurfaceSupportKHR(gpu, family, surface, &can);
    VkSurfaceCapabilitiesKHR caps;
    VkResult r = vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu, surface, &caps);
    if (!can || r != VK_SUCCESS) {
        check(r, "the window");
        vkDestroySurfaceKHR(instance, surface, nullptr);
        surface = VK_NULL_HANDLE;
        return;
    }
    uint32_t n = 0;
    vkGetPhysicalDeviceSurfaceFormatsKHR(gpu, surface, &n, nullptr);
    std::vector<VkSurfaceFormatKHR> formats(n);
    vkGetPhysicalDeviceSurfaceFormatsKHR(gpu, surface, &n, formats.data());
    if (!n) return;
    VkSurfaceFormatKHR f = formats[0];
    for (auto &x : formats) {
        if ((x.format == VK_FORMAT_R8G8B8A8_UNORM || x.format == VK_FORMAT_B8G8R8A8_UNORM) && x.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
            f = x;
            break;
        }
    }
    vkGetPhysicalDeviceSurfacePresentModesKHR(gpu, surface, &n, nullptr);
    std::vector<VkPresentModeKHR> modes(n);
    vkGetPhysicalDeviceSurfacePresentModesKHR(gpu, surface, &n, modes.data());
    VkSwapchainCreateInfoKHR i = {VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
    i.presentMode = VK_PRESENT_MODE_FIFO_KHR;
    if (!vsyncOn) {
        for (VkPresentModeKHR m : modes) {
            if (m == VK_PRESENT_MODE_MAILBOX_KHR) i.presentMode = m;
        }
        for (VkPresentModeKHR m : modes) {
            if (m == VK_PRESENT_MODE_IMMEDIATE_KHR && i.presentMode == VK_PRESENT_MODE_FIFO_KHR) i.presentMode = m;
        }
    }
    i.surface = surface;
    i.minImageCount = std::max(3u, caps.minImageCount);
    if (caps.maxImageCount) i.minImageCount = std::min(i.minImageCount, caps.maxImageCount);
    i.imageFormat = f.format;
    i.imageColorSpace = f.colorSpace;
    // A smaller picture (Crystall's resolution setting) is made bigger by the screen itself, that costs nothing
    i.imageExtent = {std::min(std::max((uint32_t)w, caps.minImageExtent.width), caps.maxImageExtent.width),
                     std::min(std::max((uint32_t)h, caps.minImageExtent.height), caps.maxImageExtent.height)};
    i.imageArrayLayers = 1;
    i.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    i.preTransform = caps.supportedTransforms & VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR ? VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR : caps.currentTransform;
    i.compositeAlpha = caps.supportedCompositeAlpha & VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR ? VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR : VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR;
    i.clipped = VK_TRUE;
    r = vkCreateSwapchainKHR(dev, &i, nullptr, &chain);
    if (r != VK_SUCCESS) {
        check(r, "pictures of the window");
        chain = VK_NULL_HANDLE;
        vkDestroySurfaceKHR(instance, surface, nullptr);
        surface = VK_NULL_HANDLE;
        return;
    }
    windowW = w;
    windowH = h;
    chainW = i.imageExtent.width;
    chainH = i.imageExtent.height;
    vkGetSwapchainImagesKHR(dev, chain, &n, nullptr);
    std::vector<VkImage> images(n);
    vkGetSwapchainImagesKHR(dev, chain, &n, images.data());
    for (VkImage x : images) {
        View *v = new View();
        v->tex = new Tex();
        v->tex->i = x;
        v->tex->f = f.format;
        v->tex->w = chainW;
        v->tex->h = chainH;
        v->tex->state.resize(1);
        screens.push_back(v);
        VkSemaphoreCreateInfo s = {VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        VkSemaphore sem = VK_NULL_HANDLE;
        vkCreateSemaphore(dev, &s, nullptr, &sem);
        drawn.push_back(sem);
    }
    LOG("window %dx%d, %u pictures, mode %d", chainW, chainH, n, i.presentMode);
}

static void submit(VkFence fence, bool last) {
    endRender();
    VkCommandBuffer c[2];
    uint32_t n = 0;
    if (cbPre) {
        afterCopies(cbPre, copiedPre);
        vkEndCommandBuffer(cbPre);
        c[n++] = cbPre;
        garbage.push_back({cur, K_COMMANDS, (uint64_t)(uintptr_t)cbPre});
    }
    if (cbMain) {
        afterCopies(cbMain, copiedMain);
        vkEndCommandBuffer(cbMain);
        c[n++] = cbMain;
        garbage.push_back({cur, K_COMMANDS, (uint64_t)(uintptr_t)cbMain});
    }
    cbPre = cbMain = VK_NULL_HANDLE;
    VkSubmitInfo s = {VK_STRUCTURE_TYPE_SUBMIT_INFO};
    s.commandBufferCount = n;
    s.pCommandBuffers = c;
    VkPipelineStageFlags stage = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    if (last && screen >= 0) {
        s.waitSemaphoreCount = s.signalSemaphoreCount = 1;
        s.pWaitSemaphores = &arrived[arrivals % 8];
        s.pWaitDstStageMask = &stage;
        s.pSignalSemaphores = &drawn[screen];
    }
    check(vkQueueSubmit(queue, 1, &s, fence), "handing a frame over");
}

static void beginPass(View *d, int n) {
    passNo++;
    ps = {};
    ps.n = n;
    ps.depth = d;
    ps.texDirty = true;
}

static void (*frameShown)(void);

static void present(View *v) {
    static int pause = 0;
    flushClear(v->tex);
    endRender();
    if (windowPlace && *windowPlace != window) chainOld = true, pause = 0;
    if (screen >= 0 || (!window && !(windowPlace && *windowPlace)) || pause-- > 0) return;
    pause = 0;
    int w = std::max(1, v->tex->w >> v->base), h = std::max(1, v->tex->h >> v->base);
    if (!chain || chainOld || w != windowW || h != windowH) {
        if (cbMain || cbPre) submit(VK_NULL_HANDLE, false);
        makeChain(w, h);
    }
    if (!chain) {
        pause = 30;  // in the background there is no window
        return;
    }
    // Getting the next picture of the screen can take a while. Then the graphics chip draws the frame meanwhile.
    static double waited = 0;
    if (cbMain && waited > 0.0003) submit(VK_NULL_HANDLE, false);
    auto before = std::chrono::steady_clock::now();
    uint32_t at = 0;
    arrivals++;
    VkResult r = vkAcquireNextImageKHR(dev, chain, 1000000000ull, arrived[arrivals % 8], VK_NULL_HANDLE, &at);
    waited = std::chrono::duration<double>(std::chrono::steady_clock::now() - before).count();
    if (r != VK_SUCCESS && r != VK_SUBOPTIMAL_KHR) {
        chainOld = true;
        arrivals--;
        return;
    }
    screen = (int)at;
    View *s = screens[at];
    s->tex->state[0] = State();
    s->tex->state[0].written = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    beginPass(nullptr, 1);
    ps.color[0] = s;
    ps.whole = 1;
    ps.pipe = presentPipe;
    static Samp *smooth = &dummySampler;
    textures[pictureName].v = v;
    textures[pictureName].s = smooth;
    textures[pictureName].pass = passNo;
    draw(0, 3, 1);
    if (!inPass) ensureRender();
    endRender();
    use(mainCommands(), s->tex, 0, 1, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0);
    ps = {};
}

// ---------------------------------------------------------------- the end of a frame

static void release(Garbage &g) {
    switch (g.kind) {
        case K_BUF: {
            Buf *b = (Buf *)(uintptr_t)g.what;
            for (auto &x : b->texel) vkDestroyBufferView(dev, x.second, nullptr);
            giveMemory(b->m);
            delete b;
            break;
        }
        case K_TEX: {
            Tex *t = (Tex *)(uintptr_t)g.what;
            if (--t->refs == 0) destroyTex(t);
            break;
        }
        case K_VIEW: {
            View *v = (View *)(uintptr_t)g.what;
            vkDestroyImageView(dev, v->v, nullptr);
            if (--v->tex->refs == 0) destroyTex(v->tex);
            delete v;
            break;
        }
        case K_SAMP: {
            Samp *s = (Samp *)(uintptr_t)g.what;
            vkDestroySampler(dev, s->s, nullptr);
            if (s->nearest != s->s) vkDestroySampler(dev, s->nearest, nullptr);
            delete s;
            break;
        }
        case K_PIPE: {
            Pipe *p = (Pipe *)(uintptr_t)g.what;
            waitReady(p);
            for (auto &x : p->variants) vkDestroyPipeline(dev, x.second, nullptr);
            for (VkShaderModule m : p->modules) vkDestroyShaderModule(dev, m, nullptr);
            delete p;
            break;
        }
        case K_MEMORY: giveMemory((Mem *)(uintptr_t)g.what); break;
        case K_TEXEL: vkDestroyBufferView(dev, (VkBufferView)g.what, nullptr); break;
        case K_COMMANDS: freeCommands.push_back((VkCommandBuffer)(uintptr_t)g.what); break;
        case K_SETS: {
            VkDescriptorPool p = (VkDescriptorPool)g.what;
            vkResetDescriptorPool(dev, p, 0);
            freePools.push_back(p);
            break;
        }
    }
}

static void commit(uint64_t serial) {
    VkFence f = VK_NULL_HANDLE;
    {
        std::lock_guard<std::mutex> g(flightLock);
        if (!freeFences.empty()) {
            f = freeFences.back();
            freeFences.pop_back();
        }
    }
    if (!f) {
        VkFenceCreateInfo i = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
        check(vkCreateFence(dev, &i, nullptr, &f), "fence");
    }
    submit(f, true);
    if (screen >= 0) {
        VkPresentInfoKHR p = {VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
        uint32_t at = screen;
        p.waitSemaphoreCount = 1;
        p.pWaitSemaphores = &drawn[at];
        p.swapchainCount = 1;
        p.pSwapchains = &chain;
        p.pImageIndices = &at;
        VkResult r = vkQueuePresentKHR(queue, &p);
        if (r != VK_SUCCESS && r != VK_SUBOPTIMAL_KHR) chainOld = true;
        screen = -1;
        if (frameShown) frameShown();
    }
    // The sets of this frame are used again when the graphics chip is done with it
    if (setPool && !sets.empty()) {
        garbage.push_back({cur, K_SETS, (uint64_t)setPool});
        setPool = VK_NULL_HANDLE;
        sets.clear();
    }
    {
        std::lock_guard<std::mutex> g(flightLock);
        flights.push_back({f, serial});
    }
    flightCond.notify_one();
    cur = serial + 1;
    uint64_t done = completed.load();
    while (!garbage.empty() && garbage.front().serial <= done) {
        release(garbage.front());
        garbage.pop_front();
    }
    // New pipelines are kept for the next start
    static uint64_t saved = 0;
    if (newPipelines.load() > 0 && cur > saved + 600) {
        saved = cur;
        newPipelines = 0;
        later(savePipelines);
    }
}

// ---------------------------------------------------------------- reading the commands

struct Reader {
    const uint8_t *p;
    template <class T> T next() {
        T v;
        memcpy(&v, p, sizeof v);
        p += sizeof v;
        return v;
    }
    int i() { return next<int>(); }
    uint64_t l() { return next<uint64_t>(); }
    double d() { return next<double>(); }
    float f() { return next<float>(); }
    template <class T> T *o() { return (T *)(uintptr_t)l(); }
};

static void setClear(Tex *t, uint32_t argb, double depth) {
    if (t->depth) {
        t->cd = (float)depth;
    } else {
        t->cc[0] = (argb >> 16 & 255) / 255.f;
        t->cc[1] = (argb >> 8 & 255) / 255.f;
        t->cc[2] = (argb & 255) / 255.f;
        t->cc[3] = (argb >> 24) / 255.f;
    }
    t->clearPending = true;
}

static void run(const uint8_t *data, size_t len) {
    Reader r = {data};
    const uint8_t *end = data + len;
    while (r.p < end) {
        int op = r.i(), a = r.i();
        if (op != OP_DRAWI && op != OP_UNIFORM && op != OP_VB && op != OP_IB && op != OP_DRAW) ps.clean = false;
        switch (op) {
            case OP_BEGIN: {
                View *c = r.o<View>(), *d = r.o<View>();
                uint32_t argb = r.i();
                r.i();
                double z = r.d();
                beginPass(d, 1);
                ps.color[0] = c;
                if (c->none) {
                    ps.n = 0;
                    ps.depth = nullptr;
                    break;
                }
                if (a & 1) {
                    // Only a whole texture can be cleared later; a single mip level is cleared now
                    if (c->base == 0) {
                        setClear(c->tex, argb, 0);
                    } else {
                        Tex *t = c->tex;
                        beginRender(&t, 1, c->base, nullptr);
                        float col[4] = {(argb >> 16 & 255) / 255.f, (argb >> 8 & 255) / 255.f, (argb & 255) / 255.f, (argb >> 24) / 255.f};
                        clearQuad(col, nullptr, 0, 0, es.w, es.h);
                    }
                }
                if ((a & 2) && d) setClear(d->tex, 0, z);
                break;
            }
            case OP_BEGIN_MULTI: {
                View *d = r.o<View>();
                int n = a & 255;
                beginPass(d, n);
                ps.whole = a >> 8 & 255;
                ps.wholeOne = a >> 16 & 255;
                for (int i = 0; i < n; i++) ps.color[i] = r.o<View>();
                break;
            }
            case OP_MIPS: mips(r.o<Tex>()); break;
            case OP_DISPATCH: {
                int x = r.i(), y = r.i(), z = r.i();
                r.i();
                dispatch(x, y, z);
                break;
            }
            case OP_CLEAR_FLOAT: {
                Tex *t = r.o<Tex>();
                for (float &x : t->cc) x = r.f();
                t->clearPending = true;
                break;
            }
            case OP_END:
                ps.n = 0;
                ps.depth = nullptr;
                break;
            case OP_PIPELINE:
                ps.pipe = r.o<Pipe>();
                ps.texDirty = true;
                break;
            case OP_UNIFORM: {
                Buf *b = r.o<Buf>();
                // Another buffer needs another set, another place in the same one does not
                if (uniforms[a].pass != passNo || uniforms[a].b != b) ps.clean = false;
                uniforms[a].b = b;
                uniforms[a].off = r.l();
                uniforms[a].pass = passNo;
                if (ps.changes < 8) ps.changed[ps.changes++] = a;
                else ps.clean = false;
                break;
            }
            case OP_TEXTURE:
                textures[a].v = r.o<View>();
                textures[a].s = r.o<Samp>();
                textures[a].pass = passNo;
                ps.texDirty = true;
                break;
            case OP_SCISSOR:
                ps.scissor = a;
                ps.sx = r.i();
                ps.sy = r.i();
                ps.sw = r.i();
                ps.sh = r.i();
                break;
            case OP_VB: ps.vb = r.o<Buf>(); break;
            case OP_IB:
                ps.ib = r.o<Buf>();
                ps.ibType = a;
                break;
            case OP_DRAWI: {
                int base = r.i(), first = r.i(), count = r.i();
                r.i();
                drawIndexed(base, first, count, std::max(1, a));
                break;
            }
            case OP_DRAW: {
                int first = r.i(), count = r.i();
                draw(first, count, std::max(1, a));
                break;
            }
            case OP_CLEAR: {
                Tex *c = r.o<Tex>(), *d = r.o<Tex>();
                uint32_t argb = r.i();
                r.i();
                double z = r.d();
                int x = r.i(), y = r.i(), w = r.i(), h = r.i();
                if (!(a & 4)) {
                    if (c) setClear(c, argb, 0);
                    if (d) setClear(d, 0, z);
                    break;
                }
                if (!c && !d) break;
                if (!(inPass && es.n == (c ? 1 : 0) && es.color[0] == c && es.depth == d && es.level == 0) || (c && c->clearPending) || (d && d->clearPending)) {
                    beginRender(&c, c ? 1 : 0, 0, d);
                }
                float col[4] = {(argb >> 16 & 255) / 255.f, (argb >> 8 & 255) / 255.f, (argb & 255) / 255.f, (argb >> 24) / 255.f};
                float zf = (float)z;
                clearQuad(c ? col : nullptr, d ? &zf : nullptr, x, y, w, h);
                break;
            }
            case OP_WRITE_BUF: {
                Buf *dst = r.o<Buf>();
                uint64_t dstOff = r.l();
                Buf *src = r.o<Buf>();
                uint64_t srcOff = r.l(), n = r.l();
                writeBuffer(dst, dstOff, src, srcOff, n);
                break;
            }
            case OP_COPY_BUF: {
                Buf *dst = r.o<Buf>();
                uint64_t dstOff = r.l();
                Buf *src = r.o<Buf>();
                VkBufferCopy c = {r.l(), dstOff, 0};
                c.size = r.l();
                beforeCopy(false);
                vkCmdCopyBuffer(cbMain, src->m->b, dst->m->b, 1, &c);
                src->lastUse = dst->lastUse = cur;
                break;
            }
            case OP_WRITE_TEX: {
                Tex *t = r.o<Tex>();
                Buf *src = r.o<Buf>();
                uint64_t off = r.l();
                int x = r.i(), y = r.i(), w = r.i(), h = r.i();
                writeTexture(t, src, off, a & 255, a >> 8, x, y, w, h, r.l());
                break;
            }
            case OP_TEX_TO_BUF: {
                Tex *t = r.o<Tex>();
                Buf *dst = r.o<Buf>();
                VkBufferImageCopy c = {};
                c.bufferOffset = r.l();
                int x = r.i(), y = r.i(), w = r.i(), h = r.i();
                if (w <= 0 || h <= 0 || a >= t->mips) break;
                flushClear(t);
                beforeCopy(false);
                use(cbMain, t, a, 1, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_READ_BIT);
                c.imageSubresource = {aspect(t), (uint32_t)a, 0, 1};
                c.imageOffset = {x, y, 0};
                c.imageExtent = {(uint32_t)w, (uint32_t)h, 1};
                vkCmdCopyImageToBuffer(cbMain, t->i, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, dst->m->b, 1, &c);
                t->lastUse = dst->lastUse = cur;
                break;
            }
            case OP_TEX_TO_TEX: {
                Tex *src = r.o<Tex>(), *dst = r.o<Tex>();
                int dx = r.i(), dy = r.i(), sx = r.i(), sy = r.i(), w = r.i(), h = r.i();
                if (w <= 0 || h <= 0 || a >= src->mips || a >= dst->mips || src == dst) break;
                flushClear(src);
                if (dx == 0 && dy == 0 && w == dst->w && h == dst->h && a == 0) dst->clearPending = false;
                flushClear(dst);
                endRender();
                VkCommandBuffer cb = mainCommands();
                use(cb, src, a, 1, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_READ_BIT);
                use(cb, dst, a, 1, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_ACCESS_TRANSFER_WRITE_BIT);
                VkImageCopy c = {};
                c.srcSubresource = {aspect(src), (uint32_t)a, 0, 1};
                c.dstSubresource = {aspect(dst), (uint32_t)a, 0, 1};
                c.srcOffset = {sx, sy, 0};
                c.dstOffset = {dx, dy, 0};
                c.extent = {(uint32_t)w, (uint32_t)h, 1};
                vkCmdCopyImage(cb, src->i, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, dst->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &c);
                src->lastUse = dst->lastUse = cur;
                break;
            }
            case OP_PRESENT: present(r.o<View>()); break;
            case OP_DELETE: garbage.push_back({cur, a, r.l()}); break;
            case OP_COMMIT: commit(r.l()); break;
            default: LOG("unknown command %d", op); return;
        }
    }
}
