// `@dan-uni/dan-any/runtime` — Zero-dependency host capability & memory limit helpers.
// Safe to import statically on constrained devices without loading Full JS/WASM or protobuf.

export {
  supportsWasmGc,
  detectWasmCapability,
  detectRuntimeProfile,
  isMemoryUnderPressure,
  selectRecommendedBackend,
  type WasmCapability,
  type HostTier,
  type RuntimeKind,
  type RuntimeProfile,
  type RuntimeProfileOptions,
  type BackendSelectionInput,
} from "../../../npm-shared/src/runtime.js";
