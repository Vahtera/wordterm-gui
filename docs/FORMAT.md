# Project format

A project is a folder with exactly one `<name>.json` file and the scenes as `.txt` files. This is the format of
terminal Wordterm; Wordterm GUI reads and writes the same files.

```json
{
  "format_version": 3,
  "name": "Novel",
  "author": "A",
  "author_info": "",
  "last_opened_scene": { "chapter": "Part 1/Why? Because: reasons", "scene": "Intro" },
  "chapters": [
    {
      "name": "Part 1",
      "children": [
        {
          "name": "Why? Because: reasons",
          "dir": "Why Because reasons",
          "children": [
            "Intro",
            { "name": "You are a - what?", "file": "You are a - what" }
          ]
        }
      ]
    }
  ]
}
```

## Chapters and scenes

* A **chapter** has a `name` and `children` (scenes and chapters, in order). It is a folder inside its parent's
  folder. Top-level chapters are folders in the project folder.
* A **scene** is either a plain string, or `{ "name", "file" }`. The scene is the file `<file>.txt` in its
  chapter's folder. A plain string means `name` = `file`.
* **Names are for display; `dir` and `file` are for the file system.** A name may contain any printable text
  (a chapter name must not contain `/`, which separates chapter names in `last_opened_scene`). `file` (scene) and
  `dir` (chapter) must be valid file and folder names on Linux, Windows and macOS: no `<>:"/\|?*`, no control
  characters, no Windows device names (`CON`, `NUL`, ...), at most 100 characters; a folder name must not end in
  a dot or a space. If `dir` is missing, the folder is named like the chapter.
* The apps derive `file` / `dir` from a name by dropping the characters that are not allowed
  (`Why? Because: reasons` becomes `Why Because reasons`), adding `_2`, `_3`, ... if the name is taken.
* Names must be unique, ignoring case, among siblings; so must the file names of scenes and the folder
  names of chapters.
* Chapters can be nested up to 5 levels. Scenes are only allowed inside chapters.

## Format versions

A project is written in the lowest version that can hold it, so a project that does not use a newer feature can
still be opened by older programs.

| Version | Meaning | Layout |
|---|---|---|
| 1 | chapters contain scenes only | chapters use `scenes` |
| 2 | chapters may contain chapters | chapters use `children` |
| 3 | some chapter has a `dir` different from its name | as version 2 |

A program that does not know a version refuses to open the project (`unsupported project format version`).
Unknown top-level keys are kept when saving.
