#include "webgl/display.h"

#include "base/memory.h"
#include "base/utility.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>

namespace mh::webgl {

namespace {

constexpr usize kMemoryBudget = 512u << 20;

EGLDisplay openDisplay()
{
    const EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, nullptr);
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, nullptr, nullptr) || !eglBindAPI(EGL_OPENGL_ES_API))
        return EGL_NO_DISPLAY;
    return display;
}

EGLDisplay sharedDisplay()
{
    static const EGLDisplay display = openDisplay();
    return display;
}

class SurfacelessDisplay final : public Display {
public:
    explicit SurfacelessDisplay(EGLContext context)
        : m_context(context)
    {
    }

    bool makeCurrent() override { return eglMakeCurrent(sharedDisplay(), EGL_NO_SURFACE, EGL_NO_SURFACE, m_context); }
    bool attachRenderbuffer(image::LiveSurface&) override { return false; }
    bool presentRenderbuffer() override { return false; }
    void setOpaque(image::LiveSurface&, bool) override {}
    void* procedure(const char* name) override { return reinterpret_cast<void*>(eglGetProcAddress(name)); }
    usize memoryBudget() const override { return kMemoryBudget; }
    void release() override
    {
        eglMakeCurrent(sharedDisplay(), EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroyContext(sharedDisplay(), m_context);
        destroyAt(this);
        memory::deallocate(Pool::Script, this, sizeof(SurfacelessDisplay));
    }

private:
    EGLContext m_context;
};

}

bool displayAvailable() { return sharedDisplay() != EGL_NO_DISPLAY; }

Display* createDisplay()
{
    const EGLDisplay display = sharedDisplay();
    if (display == EGL_NO_DISPLAY)
        return nullptr;
    const EGLint configuration[] { EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, 0, EGL_NONE };
    EGLConfig config = nullptr;
    EGLint count = 0;
    if (!eglChooseConfig(display, configuration, &config, 1, &count) || !count)
        return nullptr;
    const EGLint attributes[] { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
    const EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, attributes);
    if (context == EGL_NO_CONTEXT)
        return nullptr;
    return constructAt<SurfacelessDisplay>(memory::allocate(Pool::Script, sizeof(SurfacelessDisplay)), context);
}

}
