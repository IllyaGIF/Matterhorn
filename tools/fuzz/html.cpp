#include "fuzz_input.h"

#include "dom/document.h"
#include "dom/fragment_parser.h"

#include <stdlib.h>

using namespace mh;

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    if (size > (64u << 10))
        return 0;
    static const bool initialized = (dom::initializeMemory(), atexit(lexbor_mem_release_spare), true);
    (void)initialized;
    static AtomTable atoms;
    constexpr StringView charsets[] = { { "utf-8", 5 }, { "windows-1251", 12 }, { "shift_jis", 9 }, { "gb18030", 7 }, { "utf-16le", 8 }, { "euc-kr", 6 }, { "iso-2022-jp", 11 }, {} };
    fuzz::Input input(data, size);
    const u8 mode = input.byte();
    const StringView charset = charsets[mode & 7];
    const usize step = mode & 8 ? 1 + input.byte() : size;
    dom::Document document(atoms);
    document.setScripting(mode & 16);
    if (!(mode & 32 ? document.beginXml(charset) : document.begin(charset)))
        return 0;
    while (!input.isEmpty()) {
        const StringView chunk = input.take(step);
        if (!document.append(reinterpret_cast<const u8*>(chunk.data()), chunk.length()))
            return 0;
    }
    if (!document.finish())
        return 0;
    if (dom::Element* root = document.documentElement()) {
        const StringView markup(reinterpret_cast<const char*>(data) + 1, size - 1);
        dom::parseWellFormedFragment(document, *lxb_dom_interface_node(root), markup);
    }
    return 0;
}
