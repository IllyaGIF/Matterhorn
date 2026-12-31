#include "fuzz_input.h"

#include "css/media_query.h"
#include "css/stylesheet.h"

using namespace mh;

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    if (size > (64u << 10))
        return 0;
    static AtomTable atoms;
    fuzz::Input input(data, size);
    const u8 mode = input.byte();
    const StringView text = input.rest();
    const css::StyleSheetParseOptions options { atoms, css::CascadeOrigin::Author, (mode & 1) != 0, StringView("https://example.com/a.css", 25) };
    if (css::StyleSheet* sheet = css::parseStyleSheet(text, options))
        css::destroyStyleSheet(sheet);
    Arena arena(Pool::Style);
    css::DeclarationBlock block {};
    css::parseDeclarationList(text, options, arena, block);
    css::evaluateSupportsCondition(text, options);
    return 0;
}
