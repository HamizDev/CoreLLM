# CoreLLM chat activity and PiP

- Each reply starts with its activity collapsed. The first tap reveals a timeline and the available model text. Each tool row independently reveals plain-text details. Manual selection remains stable while updates arrive. No changes to tool execution or workspace permissions.
- Use an understated animated symbol while a reply is active and respect Reduce Motion. Display a rolling visible-character rate for received output; before text arrives display elapsed time. Never infer hidden reasoning speed from total billed tokens.
- Consolidate model reasoning and service tier under one native picker. Preserve the selected tier, supported choices, and the existing separate workspace controls.
- Draw a cached runtime image from the same artwork as the app icon in the existing 640×360 PiP frame. Do not change lifecycle or background execution.
- Verify the regression at source and via Swift syntax parsing here. The PiP render, VoiceOver and layout need an Xcode/iPhone smoke test before release.
