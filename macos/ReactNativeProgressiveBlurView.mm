// TUGEN macOS port of ios/ReactNativeProgressiveBlurView.mm + ios/Views/ProgressiveBlurView.swift +
// ios/Views/VariableBlurView.swift.
//
// Logic is the same as on iOS: the props (blurAmount, blurType, direction, startOffset,
// reducedTransparencyFallbackColor), the gradient mask per direction and the reduced-transparency
// fallback. Only the drawing calls differ:
//   iOS   — UIVisualEffectView, private CAFilter "variableBlur" on its backdrop subview layer;
//   macOS — private CABackdropLayer (the layer NSVisualEffectView itself is built on) with the same
//           CAFilter "variableBlur" and mask. It samples the window content behind the view and
//           blurs it on the GPU in Core Animation, no CPU drawing per frame.
// If the private class or filter is missing, it degrades like Android: a uniform within-window
// NSVisualEffectView masked by the same gradient (blur fades out instead of varying in radius).
//
// RISK (as on iOS): private Core Animation API, reached by name and guarded so that a missing
// class/key degrades to the fallback instead of crashing.

#import "ReactNativeProgressiveBlurView.h"

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

#import <react/renderer/components/ReactNativeBlurViewSpec/ComponentDescriptors.h>
#import <react/renderer/components/ReactNativeBlurViewSpec/EventEmitters.h>
#import <react/renderer/components/ReactNativeBlurViewSpec/Props.h>
#import <react/renderer/components/ReactNativeBlurViewSpec/RCTComponentViewHelpers.h>

using namespace facebook::react;

// Same directions as VariableBlurDirection (ios/Views/VariableBlurView.swift) plus the horizontal
// one added by TUGEN
typedef NS_ENUM(NSInteger, TGVariableBlurDirection) {
  TGVariableBlurDirectionTopClearBottom,
  TGVariableBlurDirectionBottomClearTop,
  TGVariableBlurDirectionCenterClearTopAndBottom,
  TGVariableBlurDirectionLeftAndRightClearCenter,
};

static TGVariableBlurDirection TGDirectionFromProps(ReactNativeProgressiveBlurViewDirection direction)
{
  switch (direction) {
    case ReactNativeProgressiveBlurViewDirection::BlurredBottomClearTop:
      return TGVariableBlurDirectionBottomClearTop;
    case ReactNativeProgressiveBlurViewDirection::BlurredCenterClearTopAndBottom:
      return TGVariableBlurDirectionCenterClearTopAndBottom;
    case ReactNativeProgressiveBlurViewDirection::BlurredLeftAndRightClearCenter:
      return TGVariableBlurDirectionLeftAndRightClearCenter;
    default:
      return TGVariableBlurDirectionTopClearBottom;
  }
}

static const CGFloat TGMaskSize = 100;

/// Linear gradient of alpha stops (opaque black = full blur, clear = none) along x or y
static CGImageRef TGCreateMask(const CGFloat *locations, const CGFloat *alphas, size_t count, BOOL horizontal)
{
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(
      NULL, (size_t)TGMaskSize, (size_t)TGMaskSize, 8, 0, space, kCGImageAlphaPremultipliedLast);
  CGFloat components[4 * 8];
  for (size_t i = 0; i < count; i++) {
    components[i * 4 + 0] = 0;
    components[i * 4 + 1] = 0;
    components[i * 4 + 2] = 0;
    components[i * 4 + 3] = alphas[i];
  }
  CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, count);
  CGPoint start = CGPointMake(0, 0);
  CGPoint end = horizontal ? CGPointMake(TGMaskSize, 0) : CGPointMake(0, TGMaskSize);
  CGContextDrawLinearGradient(context, gradient, start, end, 0);
  CGImageRef image = CGBitmapContextCreateImage(context);
  CGGradientRelease(gradient);
  CGContextRelease(context);
  CGColorSpaceRelease(space);
  return image;
}

/// Gradient mask per direction — same shapes as makeGradientImage in VariableBlurView.swift.
/// CoreGraphics y grows upwards, as CoreImage does there: y = 1 is the top edge
static CGImageRef TGCreateMaskForDirection(TGVariableBlurDirection direction, CGFloat startOffset)
{
  switch (direction) {
    case TGVariableBlurDirectionCenterClearTopAndBottom: {
      // iOS: clear edges, opaque plateau in the middle; edge offset clamped to 0.01…0.2
      const CGFloat edge = MAX(MIN(startOffset, 0.2), 0.01);
      const CGFloat locations[] = {0, edge, 0.5, 0.5, 1 - edge, 1};
      const CGFloat alphas[] = {0, 0, 1, 1, 0, 0};
      return TGCreateMask(locations, alphas, 6, NO);
    }
    case TGVariableBlurDirectionLeftAndRightClearCenter: {
      // TUGEN: opaque at the left and right edges, clear center of half-width startOffset
      const CGFloat half = MAX(MIN(startOffset, 0.45), 0);
      const CGFloat locations[] = {0, 0.5 - half, 0.5 + half, 1};
      const CGFloat alphas[] = {1, 0, 0, 1};
      return TGCreateMask(locations, alphas, 4, YES);
    }
    case TGVariableBlurDirectionBottomClearTop:
    case TGVariableBlurDirectionTopClearBottom: {
      // iOS: smoothLinearGradient from opaque at the blurred edge to clear at startOffset; the
      // smoothstep ramp is sampled into stops
      const CGFloat clearAt = MAX(MIN(startOffset, 1), 0);
      const BOOL top = direction == TGVariableBlurDirectionTopClearBottom;
      CGFloat locations[7];
      CGFloat alphas[7];
      locations[0] = 0;
      alphas[0] = top ? 0 : 1;
      for (int i = 0; i <= 4; i++) {
        const CGFloat t = (CGFloat)i / 4;
        const CGFloat eased = t * t * (3 - 2 * t);
        // top: clear at y ≤ clearAt, opaque at y = 1; bottom: mirrored
        locations[i + 1] = top ? clearAt + (1 - clearAt) * t : (1 - clearAt) * t;
        alphas[i + 1] = top ? eased : 1 - eased;
      }
      locations[6] = 1;
      alphas[6] = top ? 1 : 0;
      return TGCreateMask(locations, alphas, 7, NO);
    }
  }
  return NULL;
}

/// Port of +colorFromString: in ios/ReactNativeProgressiveBlurView.mm (NSColor instead of UIColor)
static NSColor *TGColorFromString(NSString *colorString)
{
  if (colorString.length == 0 || colorString.length > 50) {
    return [NSColor clearColor];
  }
  NSDictionary<NSString *, NSColor *> *named = @{
    @"black" : [NSColor blackColor],
    @"blue" : [NSColor blueColor],
    @"brown" : [NSColor brownColor],
    @"clear" : [NSColor clearColor],
    @"cyan" : [NSColor cyanColor],
    @"magenta" : [NSColor magentaColor],
    @"gray" : [NSColor grayColor],
    @"green" : [NSColor greenColor],
    @"orange" : [NSColor orangeColor],
    @"purple" : [NSColor purpleColor],
    @"red" : [NSColor redColor],
    @"transparent" : [NSColor clearColor],
    @"white" : [NSColor whiteColor],
    @"yellow" : [NSColor yellowColor],
  };
  NSColor *namedColor = named[colorString.lowercaseString];
  if (namedColor) {
    return namedColor;
  }
  NSString *hex = [colorString hasPrefix:@"#"] ? [colorString substringFromIndex:1] : colorString;
  NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFabcdef"] invertedSet];
  if (hex.length == 0 || [hex rangeOfCharacterFromSet:invalid].location != NSNotFound) {
    return [NSColor clearColor];
  }
  unsigned long long value = 0;
  [[NSScanner scannerWithString:hex] scanHexLongLong:&value];
  CGFloat r = 0, g = 0, b = 0, a = 1;
  switch (hex.length) {
    case 3:
      r = ((value >> 8) & 0xF) * 17 / 255.0;
      g = ((value >> 4) & 0xF) * 17 / 255.0;
      b = (value & 0xF) * 17 / 255.0;
      break;
    case 4:
      r = ((value >> 12) & 0xF) * 17 / 255.0;
      g = ((value >> 8) & 0xF) * 17 / 255.0;
      b = ((value >> 4) & 0xF) * 17 / 255.0;
      a = (value & 0xF) * 17 / 255.0;
      break;
    case 6:
      r = ((value >> 16) & 0xFF) / 255.0;
      g = ((value >> 8) & 0xFF) / 255.0;
      b = (value & 0xFF) / 255.0;
      break;
    case 8:
      r = ((value >> 24) & 0xFF) / 255.0;
      g = ((value >> 16) & 0xFF) / 255.0;
      b = ((value >> 8) & 0xFF) / 255.0;
      a = (value & 0xFF) / 255.0;
      break;
    default:
      return [NSColor clearColor];
  }
  return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a];
}

/// CAFilter "variableBlur" — private, reached by name as on iOS. nil if unavailable
static id TGMakeVariableBlurFilter(CGFloat radius, CGImageRef mask)
{
  Class filterClass = NSClassFromString(@"CAFilter");
  SEL filterWithType = NSSelectorFromString(@"filterWithType:");
  if (!filterClass || ![filterClass respondsToSelector:filterWithType] || !mask) {
    return nil;
  }
  @try {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    id filter = [filterClass performSelector:filterWithType withObject:@"variableBlur"];
#pragma clang diagnostic pop
    if (!filter) {
      return nil;
    }
    [filter setValue:@(radius) forKey:@"inputRadius"];
    [filter setValue:(__bridge id)mask forKey:@"inputMaskImage"];
    [filter setValue:@YES forKey:@"inputNormalizeEdges"];
    return filter;
  } @catch (NSException *exception) {
    NSLog(@"[ReactNativeProgressiveBlurView] variableBlur unavailable: %@", exception.reason);
    return nil;
  }
}

/// CABackdropLayer — private, the layer NSVisualEffectView is built on. nil if unavailable
static CALayer *TGMakeBackdropLayer(void)
{
  Class backdropClass = NSClassFromString(@"CABackdropLayer");
  if (!backdropClass || ![backdropClass isSubclassOfClass:[CALayer class]]) {
    return nil;
  }
  return [backdropClass new];
}

@interface ReactNativeProgressiveBlurView () <RCTReactNativeProgressiveBlurViewViewProtocol>
@end

@implementation ReactNativeProgressiveBlurView {
  NSView *_blurHost;
  CALayer *_backdropLayer;
  NSVisualEffectView *_fallbackView;
  CGFloat _blurAmount;
  TGVariableBlurDirection _direction;
  CGFloat _startOffset;
  NSColor *_fallbackColor;
}

+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<ReactNativeProgressiveBlurViewComponentDescriptor>();
}

- (instancetype)initWithFrame:(CGRect)frame
{
  if (self = [super initWithFrame:frame]) {
    static const auto defaultProps = std::make_shared<const ReactNativeProgressiveBlurViewProps>();
    _props = defaultProps;
    [self applyProps:*defaultProps];

    // Blur host is the first subview, behind every child (ios mounts children into the blur view)
    _blurHost = [[NSView alloc] initWithFrame:self.bounds];
    _blurHost.wantsLayer = YES;
    [self addSubview:_blurHost];
    [self rebuildBlur];
  }
  return self;
}

- (void)applyProps:(const ReactNativeProgressiveBlurViewProps &)props
{
  _blurAmount = props.blurAmount;
  _direction = TGDirectionFromProps(props.direction);
  _startOffset = props.startOffset;
  _fallbackColor = TGColorFromString([NSString stringWithUTF8String:props.reducedTransparencyFallbackColor.c_str()]);
}

- (void)updateProps:(Props::Shared const &)props oldProps:(Props::Shared const &)oldProps
{
  const auto &newProps = *std::static_pointer_cast<ReactNativeProgressiveBlurViewProps const>(props);
  [self applyProps:newProps];
  [super updateProps:props oldProps:oldProps];
  [self rebuildBlur];
}

// Fabric recycles component views: back to defaults so no setting leaks into the next mount
- (void)prepareForRecycle
{
  [super prepareForRecycle];
  static const auto defaultProps = std::make_shared<const ReactNativeProgressiveBlurViewProps>();
  _props = defaultProps;
  [self applyProps:*defaultProps];
  [self rebuildBlur];
}

/// Apply the current props: variable blur on the backdrop layer, or the masked fallback
- (void)rebuildBlur
{
  [CATransaction begin];
  [CATransaction setDisableActions:YES];

  // Reduced transparency: no blur, solid fallback colour (as UIAccessibility.isReduceTransparencyEnabled on iOS)
  if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency) {
    [_backdropLayer removeFromSuperlayer];
    _backdropLayer = nil;
    [_fallbackView removeFromSuperview];
    _fallbackView = nil;
    _blurHost.layer.backgroundColor = _fallbackColor.CGColor;
    [CATransaction commit];
    return;
  }
  _blurHost.layer.backgroundColor = nil;

  CGImageRef mask = TGCreateMaskForDirection(_direction, _startOffset);
  id filter = TGMakeVariableBlurFilter(_blurAmount, mask);
  if (filter && !_backdropLayer) {
    _backdropLayer = TGMakeBackdropLayer();
    if (_backdropLayer) {
      [_blurHost.layer addSublayer:_backdropLayer];
    }
  }

  if (filter && _backdropLayer) {
    [_fallbackView removeFromSuperview];
    _fallbackView = nil;
    _backdropLayer.filters = @[ filter ];
    [self updateBackdropScale];
  } else {
    [_backdropLayer removeFromSuperlayer];
    _backdropLayer = nil;
    [self applyFallbackWithMask:mask];
  }
  [self layoutBlur];

  if (mask) {
    CGImageRelease(mask);
  }
  [CATransaction commit];
}

/// Android-like fallback: uniform within-window blur faded by the same gradient
- (void)applyFallbackWithMask:(CGImageRef)mask
{
  if (!_fallbackView) {
    _fallbackView = [[NSVisualEffectView alloc] initWithFrame:_blurHost.bounds];
    _fallbackView.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    _fallbackView.material = NSVisualEffectMaterialHUDWindow;
    _fallbackView.state = NSVisualEffectStateActive;
    [_blurHost addSubview:_fallbackView];
  }
  _fallbackView.maskImage = mask ? [[NSImage alloc] initWithCGImage:mask size:NSZeroSize] : nil;
}

- (void)updateBackdropScale
{
  if (!_backdropLayer) {
    return;
  }
  const CGFloat scale = self.window ? self.window.backingScaleFactor : NSScreen.mainScreen.backingScaleFactor;
  @try {
    [_backdropLayer setValue:@(scale) forKey:@"scale"];
  } @catch (NSException *exception) {
    // Older systems without the key: the default scale is used
  }
}

- (void)layoutBlur
{
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  _blurHost.frame = self.bounds;
  _backdropLayer.frame = _blurHost.layer.bounds;
  _fallbackView.frame = _blurHost.bounds;
  [CATransaction commit];
}

- (void)layoutSubviews
{
  [super layoutSubviews];
  [self layoutBlur];
}

- (void)didMoveToWindow
{
  [super didMoveToWindow];
  // As on iOS: the filter can be stripped while detached, reapply on window entry
  if (self.window) {
    [self rebuildBlur];
  }
}

- (void)viewDidChangeBackingProperties
{
  [super viewDidChangeBackingProperties];
  [self updateBackdropScale];
}

// Children above the blur host (index 0)
- (void)mountChildComponentView:(RCTUIView<RCTComponentViewProtocol> *)childComponentView index:(NSInteger)index
{
  [self insertSubview:childComponentView atIndex:index + 1];
}

- (void)unmountChildComponentView:(RCTUIView<RCTComponentViewProtocol> *)childComponentView index:(NSInteger)index
{
  [childComponentView removeFromSuperview];
}

@end
