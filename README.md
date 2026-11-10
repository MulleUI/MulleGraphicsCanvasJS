# MulleGraphicsCanvasJS

JavaScript binding for the MulleGraphics Canvas 2D API.

This library owns the `MulleJS(Canvas)` and `MulleJS(MulleUI)` categories and
the `mulle-js-canvas` bridge. Generic JavaScript helpers such as
`MulleJS(Math)` and `MulleJS(Layout)` stay in
[MulleGraphicsJS](https://github.com/MulleUI/MulleGraphicsJS).


## mulle-sde

This is a [mulle-sde](//github.com/mulle-sde) project. mulle-sde combines
recursive package management with cross-platform builds via **cmake**:

| Action  | Command                               | Description               |
|---------|---------------------------------------|---------------------------|
| Build   | `mulle-sde craft [--release/--debug]` | Builds into local `kitchen` folder |
| Add     | `mulle-sde dependency add --c --github <|GITHUB_USER|> MulleGraphicsCanvasJS` | Add MulleGraphicsCanvasJS to another mulle-sde project as a dependency |
| Install | `mulle-sde install --prefix /usr/local https://github.com/<|GITHUB_USER|>/MulleGraphicsCanvasJS.git` | Like `make install` |


### Manual Installation


Install the requirements:

| Requirements                                      | Description             |
|---------------------------------------------------|-------------------------|
| [some-requirement](//github.com/some/requirement) | Some requirement        |


Install into `/usr/local`:

``` sh
cmake -B build \
      -DCMAKE_INSTALL_PREFIX=/usr/local \
      -DCMAKE_PREFIX_PATH=/usr/local \
      -DCMAKE_BUILD_TYPE=Release &&
cmake --build build --config Release &&
cmake --install build --config Release
```
