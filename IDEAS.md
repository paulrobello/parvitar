# Parvitar Project Ideas

This document tracks fun, creative, and technical ideas for future development of the Parvitar avatar system.

## 🎙️ Audio & Voice
### Speech-to-Text Thought Bubbles
- **Concept:** Display real-time captions in a sketchy thought bubble.
- **Details:** Leverage macOS native speech recognition to show what the user is saying, perfect for accessibility and "sketchy" procedural aesthetics.

### Beat-Reactive Accessories
- **Concept:** Drive accessory motion from microphone energy.
- **Details:** Tie beanie pom-pom bounce, antenna sway, and necklace swing to `Audio Mouth` intensity so idle speech looks lively and musical.

### Comic SFX Auto-Bubbles
- **Concept:** Spawn comic-style text overlays from voice dynamics.
- **Details:** Trigger words like "BLAH", "WOW", "LOL" when jaw open and mic amplitude spikes; color-match bubble outlines to current stroke color.

## ✨ Visual Effects & Flair
### Emotion-Driven Particles
- **Concept:** Trigger particle effects based on detected face blendshapes.
- **Examples:**
    - **Smile:** Stars or sparkles.
    - **Surprise:** Vertical shock lines (anime style).
    - **Angry:** Steam clouds or red facial pulse.

### "Doodle Mode" Air-Painting
- **Concept:** Use hand tracking to "draw" in the virtual camera space.
- **Details:** Let the user paint temporary backgrounds or annotate their screen by moving their hands in the air.

### Palette Pulse
- **Concept:** Animate avatar palette based on expression.
- **Details:** Interpolate eye, mouth, and stroke colors using smile/frown/surprise blendshapes. Keep user-selected colors as anchors and apply small rhythmic shifts.

### Speed Lines + Impact Frames
- **Concept:** Add manga-style motion accents during fast head movement.
- **Details:** Use head rotation velocity already computed for accessory inertia to trigger speed lines and a single-frame "impact flash."

### Background Scene Director
- **Concept:** Let gestures cycle and stage backgrounds live.
- **Details:** `openPalm` cycles background mode (solid/custom/green/transparent), `point` can nudge camera height, and `peace` can zoom in for "close-up mode."

## 🛠️ Technical Enhancements
### Advanced Hand Gestures
- **Concept:** Recognize specific hand shapes (Peace sign, Thumbs up, Heart) to trigger emotes or UI actions automatically.

## 🤖 Procedural Avatar Specific Ideas

### Gesture Macros (Current Gesture Set)
- **Concept:** Map existing gestures (`thumbsUp`, `peace`, `point`, `openPalm`) to live avatar actions.
- **Details:** Examples: `thumbsUp` toggles glasses, `peace` flips hair style, `point` cycles hand style, `openPalm` toggles beanie + necklace combo.

### Accessory Physics Personalities
- **Concept:** Different physics behavior profiles.
- **Details:** Add "Calm", "Bouncy", "Chaotic" profiles by tuning rope gravity/damping for tie, antennae, earrings, necklace, and long-hair ropes.

### Accessory Auto-Stylist
- **Concept:** Rule-based combos that avoid visual clashes.
- **Details:** Example logic: beanie disables large front hair; antennae suggest no glasses bridge clipping; necklace color auto-contrasts with head fill.

### Pose-to-Camera Director
- **Concept:** Auto camera framing from head translation.
- **Details:** On big lean-ins, smoothly zoom out and raise camera height to keep the avatar fully in frame while retaining current manual zoom as baseline.

### Procedural Story Mode
- **Concept:** Trigger "character states" from expression trends.
- **Details:** If smiles dominate for 30s, shift toward playful style (spikes, bright pupils); if neutral/low motion dominates, shift to chill style (bob, muted palette).

### Hand Trail Ribbon Mode
- **Concept:** Add ribbon trails to wrists/fingertips.
- **Details:** Reuse hand mapping and rope mechanics to leave temporary ink-like trails in avatar space, with decay and color tied to hand color.

### Live Option Recorder + Replays
- **Concept:** Record procedural option changes as a timeline.
- **Details:** Capture style/hair/accessory/color/camera toggles over time and replay them as "performance scripts" for stream intros.
