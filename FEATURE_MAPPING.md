# Feature Parity: Wordterm TUI to Flutter GUI

## Current State (ReadOnly Flutter GUI)

The Flutter GUI is currently read-only. It can:
- Open and display Wordterm projects
- Show chapter/scene hierarchy in navigator
- Display text in reader pane
- Show word counts
- Apply themes
- Adjust reader settings (font size, typeface, word wrap)
- Navigate between scenes with keyboard (desktop) or tap (mobile)

## Features to Add (Make it Read/Write)

### Core Writing Features

1. **Project Creation** (Go: `project.Create`, `main.go:file.go:83`)
   - File: `lib/ui/project_screen.dart`
   - Add "New Project..." menu item (File menu)
   - Create project dialog with name, author, destination folder
   - Create project folder, chapter, scene, metadata

2. **Save Project** (Go: `storage.Session.Save`, `model.go:save()`)
   - File: `lib/models/project.dart`, `lib/storage/project_source.dart`
   - Add save functionality to ProjectSource
   - Track changes in working copy
   - Sync to original on save
   - Detect external changes and prompt

3. **Save As...** (Go: `model.go:saveAs()`)
   - Clone project to new location
   - Update session to point to new location

4. **Editor with Undo/Redo** 
   - File: `lib/ui/reader_pane.dart` (new)
   - Add TextField with:
     - Proper text handling (CRLF normalization)
     - Word wrap toggle
     - Cursor positioning
     - Undo/redo stack

### Chapter/Scene Management

5. **Add Chapter** (Go: `project.AddChapter`)
   - Right-click or + button in navigator
   - Create directory and update metadata

6. **Add Scene** (Go: `project.AddScene`)
   - Add new empty scene file
   - Update chapter metadata

7. **Delete Chapter/Scene** (Go: `project.DeleteChapter`, `project.DeleteScene`)
   - Delete from filesystem
   - Update metadata
   - Check if chapter is empty before deleting

8. **Rename Chapter/Scene** (Go: `project.RenameChapter`, `project.RenameScene`)
   - Rename filesystem objects
   - Update metadata
   - Rename scene file if needed

9. **Move Chapter/Scene** (Go: `project.MoveChapter`, `project.MoveScene`)
   - Reorder in metadata
   - Move files between folders if needed

### Navigation & UI

10. **Main Menu** (Go: `menu.go`, `model.go`)
    - File menu: New Project, Open Project, Save, Save As, Quit
    - Settings menu: Navigator Size, Write Size, Theme, etc.
    - Help menu: About, Keys

11. **Screenwriter Mode** (Go: `screenwriterView`, `toggleScreenwriter`)
    - Full-screen editor
    - Centered cursor
    - Toggle with F11

12. **Keybinding Rebinding** (Go: `themeui.go`, `model.rebind`)
    - Settings > Rebind Keys
    - Change key bindings
    - Cannot rebind Esc (reserved for menu)

### Settings

13. **Autosave** (Go: `model.go:autosave`, `settings.go`)
    - Toggle autosave on/off
    - Configure interval (min 5 seconds)
    - Pause when original changed externally

14. **Working Copy System**
    - Session tracking changes
    - Recovery from crashes
    - `wordterm` temp directory for working copies

### UI Dialogs

15. **About Dialog** - Show version, license
16. **Help/Key Dialog** - Show key bindings
17. **Adjust Size Dialog** - Navigator width, Writer width
18. **Confirm Delete Dialog** - "Delete chapter/scene? (y/n)"
19. **Rename Dialog** - Text input for new name

## File Changes Required

### New Files
- `lib/ui/editor.dart` - Text editor with undo/redo
- `lib/ui/about_dialog.dart` - About dialog
- `lib/ui/rebind_dialog.dart` - Key rebinding dialog
- `lib/ui/adjust_dialog.dart` - Size adjustment dialog

### Modified Files
- `lib/models/project.dart` - Make mutable, add write methods
- `lib/models/scene.dart` - Add serialization
- `lib/models/chapter.dart` - Add serialization
- `lib/storage/project_source.dart` - Add abstract write methods
- `lib/storage/io_project_source.dart` - Implement write methods
- `lib/storage/android_saf_project_source.dart` - Add write support (requires platform code)
- `lib/storage/ios_project_source.dart` - Add write support (requires platform code)
- `lib/ui/project_screen.dart` - Core read/write implementation
- `lib/settings/app_settings.dart` - Add autosave, reopen last project
- `lib/settings/wordterm_config.dart` - Add theme config path import support
- `lib/main.dart` - Add menu bar, key handling

## Platform-Specific Notes

### Android (SAF)
- Already has pickProjectFolder() 
- Need to add: readFile, writeFile, deleteFile, createDirectory, renameFile
- Platform channel handles actual file operations

### iOS
- Already has pickProjectFolder() via bookmark
- Need similar write operations through platform channel

### Desktop (Windows/macOS/Linux)
- Use file_selector or direct path access
- Full read/write capabilities available