// The slice of Chrome's Prompt API (built-in Gemini Nano) that Platecard reads directly. Model
// calls themselves go through Firebase AI Logic; this is only for the availability check.
type LanguageModelAvailability = "unavailable" | "downloadable" | "downloading" | "available";

interface LanguageModelStatic {
  availability(options?: {
    expectedInputs?: Array<{ type: "text" | "image" | "audio"; languages?: string[] }>;
    expectedOutputs?: Array<{ type: "text"; languages?: string[] }>;
  }): Promise<LanguageModelAvailability>;
}

declare var LanguageModel: LanguageModelStatic | undefined;
