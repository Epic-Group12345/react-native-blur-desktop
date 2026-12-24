// TUGEN macOS port: the library's other Fabric components (BlurView, VibrancyView, LiquidGlassView,
// LiquidGlassContainer) are not ported yet — on macOS they render their children like a plain View.
//
// They must still exist: codegen's RCTThirdPartyComponentsProvider registers every name from
// package.json codegenConfig.ios.componentProvider as @{name: NSClassFromString(name)}, and a missing
// class is a nil value in an NSDictionary literal — the app would crash at launch.

#import <React/RCTViewComponentView.h>

#import <react/renderer/components/ReactNativeBlurViewSpec/ComponentDescriptors.h>
#import <react/renderer/components/ReactNativeBlurViewSpec/Props.h>

using namespace facebook::react;

@interface ReactNativeBlurView : RCTViewComponentView
@end

@implementation ReactNativeBlurView
+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<ReactNativeBlurViewComponentDescriptor>();
}
@end

@interface ReactNativeVibrancyView : RCTViewComponentView
@end

@implementation ReactNativeVibrancyView
+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<ReactNativeVibrancyViewComponentDescriptor>();
}
@end

@interface ReactNativeLiquidGlassView : RCTViewComponentView
@end

@implementation ReactNativeLiquidGlassView
+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<ReactNativeLiquidGlassViewComponentDescriptor>();
}
@end

@interface ReactNativeLiquidGlassContainer : RCTViewComponentView
@end

@implementation ReactNativeLiquidGlassContainer
+ (ComponentDescriptorProvider)componentDescriptorProvider
{
  return concreteComponentDescriptorProvider<ReactNativeLiquidGlassContainerComponentDescriptor>();
}
@end
