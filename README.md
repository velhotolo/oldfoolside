# Old Fool's IDE

![Lua](https://img.shields.io/badge/Lua-2C2D72?style=for-the-badge&logo=lua&logoColor=white)
![LÖVE](https://img.shields.io/badge/L%C3%96VE-11.5-EA316E?style=for-the-badge&logo=love&logoColor=white)
![Kotlin](https://img.shields.io/badge/Kotlin-7F52FF?style=for-the-badge&logo=kotlin&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-20CC66?style=for-the-badge)
![Status](https://img.shields.io/badge/Status-Active%20Development-blue?style=for-the-badge)

A lightweight, fast, and self-contained **Lua, Luau, LÖVE2D, and Kotlin code editor** built from scratch *inside* LÖVE 11.5.

**Old Fool's IDE** was born out of the desire to understand how code editors actually work under the hood—no Electron, no heavy frameworks, just pure Lua tables, custom rendering, and direct control over every keystroke and pixel.  
I'm currently coding all my projects in it, and so far, so good. I just need to remember to commit more often :(

---

## Dev-Log

- **Earlier:** After I adjusted the searchbar, the app started freezing out of nowhere. I tried to search on each file and think what the hell happened, but no luck. So, although I hate AI, I asked to check the code and find any issues that might cause it to freeze. It found 3 (apparently—I also don't trust AIs) places where we might have a problem. I addressed everything (I had stopped using it and went back to `micro`, but now I'm testing it again) and uploaded the fix. I also found out that the files made by `makelove` had tiny fonts and were impossible to read or use, so those releases are useless for now. I'm working on a bash script to make the package with icons, documentation, and all the good stuff. As of now, download everything with LÖVE installed, go to the folder, and type `love .`.
- **27/11/26:** Corrected search bar bug. Slicing letters was still causing issues, but I think now it's gone for good. Added defensive functions to make some modules bulletproof. Still thinking on how to recreate the `Ctrl + O` effect on other systems.
- **02/12/26:** udabalabadoodeeeee weee beeee dadupaabaabeeeeelapapapabebeeee weeehooolaleeepaapeeeeee!!!! Looks like the freezing and closing are gone. Have fun! yaaahoooo! And I'll try to build packages soon for another release.
- **03/12/26:** Big milestone: **Kotlin support is in!** I was thinking about an accessible, commercial, well-known language, and I opted for Kotlin. You can now write, compile, and run Kotlin apps (`.kt`, `.kts` scripts, and Gradle projects) directly inside Old Fool's IDE. Compilation and execution run in a background LÖVE thread (`kotlin_worker.lua`), so the editor stays responsive while `kotlinc` does its thing, and compiler errors highlight the exact line in your tab.

---

## Features

- **Multi-Language Support (`F4`):** Switch seamlessly between **Lua**, **Luau (Roblox)**, and **Kotlin**—or let the IDE detect the language automatically by file extension (`.lua`, `.luau`, `.kt`, `.kts`). The active mode is shown in *The Abyss* status bar.
- **Kotlin Compilation & Execution (`F5`):**
  - Compiles `.kt` files into a runnable `.jar` (`kotlinc -include-runtime`) and executes it with `java -jar` in a background thread so the UI never freezes.
  - Supports **Kotlin Scripts (`.kts`)** via `kotlinc -script`.
  - Automatically detects **Gradle projects** (`build.gradle.kts` / `build.gradle`) and runs `./gradlew run` (or `gradle run`).
  - Streams live build and program output straight into the integrated Terminal (`F3`) and highlights compiler error lines directly in the editor.
- **Multi-Tab Editing & Split-Screen (`F2`):** Work across multiple files, rename tabs inline (`Ctrl+R`), drag-and-drop files onto the window, scroll the tab bar for tons of open tabs, or split the viewport into two independent panes.
- **Syntax Highlighting & Validation:** Real-time Lua/Luau syntax checking with instant error reporting in *The Abyss*, plus dedicated Kotlin syntax highlighting (`//`, `/* */`, `@Annotations`, types, and keywords).
- **Built-in Autocomplete & Macros:** Context-aware popup backed by a dictionary covering Lua stdlib, **LÖVE 11.5**, **Luau/Roblox**, and **Kotlin**, plus instant `Tab`-triggered code macros.
- **In-File Search (`Ctrl+F`):** Fast, debounced, case-insensitive search overlay with match counter and jump-to-line highlighting.
- **Full Text Editing Essentials:** UTF-8 safe cursor/deletion, smart auto-indentation (Lua blocks and Kotlin `{ }` braces), on-save Lua formatting, autosave, mouse & keyboard selection, clipboard support (`Ctrl+C/X/V`), line duplication (`Ctrl+D`), and Undo/Redo history per tab.
- **Integrated Terminal (`F3`):** Built-in command shell overlay to run quick commands and view Kotlin build/program output.
- **Built-in Shortcuts Overlay (`F1`):** Clean two-column cheat sheet accessible anytime without leaving the editor.

---

## Requirements & Running

### Base IDE (Lua / LÖVE2D)
1. Install **[LÖVE 11.5](https://love2d.org/)**.
2. *(Linux optional)* Install `zenity` if you want to use the `Ctrl+O` native file picker (drag-and-drop works on all platforms).
3. Clone this repository and launch it with LÖVE:

```bash
git clone [https://github.com/YOUR_USERNAME/old-fools-ide.git](https://github.com/YOUR_USERNAME/old-fools-ide.git)
cd old-fools-ide
love .
```

<img width="3832" height="2100" alt="image" src="https://github.com/user-attachments/assets/2514925d-5d56-4102-acd8-028e6f4ade7d" />

<img width="3832" height="2100" alt="image" src="https://github.com/user-attachments/assets/952ed827-d70d-400c-acad-9265ca599dc2" />

