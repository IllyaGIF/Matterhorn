#import <UIKit/UIKit.h>

namespace mh::browser {

bool lightAppearance();
void setLightAppearance(bool light);
UIScrollViewIndicatorStyle indicatorStyle();
UIKeyboardAppearance keyboardAppearance();
UIFont* lightFont(CGFloat size);
UIColor* baseColor();
UIColor* textColor();
UIColor* barColor();
UIColor* raisedColor();
UIColor* groupColor();
UIColor* secondaryTextColor();
UIColor* disabledColor();
UIColor* privateColor();
UIColor* raisedPrivateColor();
void useNeutralInputColors(UITextField* field);
UIImage* maskGlyph(UIColor* color);
UIImage* closeGlyph(UIColor* color);
UIImage* stopGlyph(UIColor* color);
UIImage* backGlyph(UIColor* color);
UIImage* forwardGlyph(UIColor* color);
UIImage* upGlyph(UIColor* color);
UIImage* downGlyph(UIColor* color);
UIImage* reloadGlyph(UIColor* color);
UIImage* addGlyph(UIColor* color);
UIImage* menuGlyph(UIColor* color);
UIImage* contrastGlyph(UIColor* color);
UIImage* lockGlyph(UIColor* color, bool closed);
UIImage* starGlyph(UIColor* color, bool filled);
UIImage* tabCountGlyph(UIColor* color, NSUInteger count);
UIImage* checkGlyph(UIColor* color);
UIImage* roundMarkGlyph(bool selected);
UIImage* chevronGlyph(UIColor* color);
UIImage* searchGlyph(UIColor* color);
UIImage* homeGlyph(UIColor* color);
UIImage* globeGlyph(UIColor* color);
UIImage* barsGlyph(UIColor* color);
UIImage* textSizeGlyph(UIColor* color);
UIImage* shieldGlyph(UIColor* color);
UIImage* popupGlyph(UIColor* color);
UIImage* desktopGlyph(UIColor* color);
UIImage* pictureGlyph(UIColor* color);
UIImage* codeGlyph(UIColor* color);
UIImage* clockGlyph(UIColor* color);
UIImage* trashGlyph(UIColor* color);
UIImage* mountainImage();
UIButton* dismissButton(id target, SEL action);
void setDismissGlyphExtent(UIButton* button, CGFloat extent);
UIImage* appearancePreview(bool light);

}
