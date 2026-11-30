// Port of App/Core/RoutingPolicy.swift. What the router knows at the moment of a call; note what
// is absent: the allergy profile. It never reaches any model, on-device or cloud.
import type { Route } from "./models";

export interface RoutingInputs {
  /** Chrome's built-in model reports `available` */
  onDeviceAvailable: boolean;
  /** Remote Config `on_device_enabled`, and `web_inference_mode` is not `only_in_cloud` */
  onDeviceEnabled: boolean;
  /** Firebase started (config present) */
  cloudConfigured: boolean;
  /** Remote Config `cloud_explain_enabled` */
  cloudExplainEnabled: boolean;
  online: boolean;
}

/** Menu line -> pack dish match plus English gloss. 1st on-device, 2nd cloud (dish lines only,
 * never profile data), else spelling rules only. */
export function matchRoute(i: RoutingInputs): Route {
  if (i.onDeviceAvailable && i.onDeviceEnabled) return "onDevice";
  if (i.online && i.cloudConfigured) return "cloud";
  return "rules";
}

/** "Explain this dish" needs world knowledge; the small on-device model invents recipes, so this is
 * cloud only. null = button disabled. */
export function explainRoute(i: RoutingInputs): Route | null {
  return i.online && i.cloudConfigured && i.cloudExplainEnabled ? "cloud" : null;
}

/** Why the explain button is disabled, in plain English, or null when it works. */
export function explainUnavailableReason(i: RoutingInputs): string | null {
  if (!i.online) return "Needs internet";
  if (!i.cloudConfigured) return "Cloud is not set up in this build";
  if (!i.cloudExplainEnabled) return "Turned off for now";
  return null;
}
