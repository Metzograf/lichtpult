# Third-party components

Lichtpult contains no third-party Swift packages.

## AI models

This repository and the app do not contain a model. The app downloads a model from Hugging Face only after you choose it. Each file is pinned to a revision and a SHA-256 checksum in [`Models.swift`](https://github.com/Metzograf/lichtpult/blob/main/Sources/LichtpultKit/Models.swift).

| Model | Core ML version | Original | License on Hugging Face |
|---|---|---|---|
| SigLIP 2 Base | [palmier-io/siglip2-base-coreml](https://huggingface.co/palmier-io/siglip2-base-coreml) | [Google](https://huggingface.co/google/siglip2-base-patch16-256) | Apache 2.0 |
| SigLIP 2 So400m | [raphtlw/siglip2-so400m-patch16-384-coreml](https://huggingface.co/raphtlw/siglip2-so400m-patch16-384-coreml) | [Google](https://huggingface.co/google/siglip2-so400m-patch16-384) | Apache 2.0 |

SigLIP 2 uses the vocabulary of the Gemma tokenizer. The model pages give Apache 2.0 for the complete download. The [Gemma terms](https://ai.google.dev/gemma/terms) do not mention tokenizers. If you distribute the model files yourself, read both.

## Methods

- The measurement of blur follows Crété et al., "The blur effect: perception and estimation with a new no-reference perceptual blur metric" (2007).
- SQLite is in the public domain. The app uses the version that comes with macOS.

## Pictures

The app icon and the photos in the screenshots were made with an image generator. The MIT license covers the code. It does not cover the name "Lichtpult" and the app icon.
