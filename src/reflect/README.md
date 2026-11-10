# Header files in `reflect`

## External consumption only

### `MulleGraphicsCanvasJS-export.h`

This file is generated for the Objective-C envelope header (typically
`MulleGraphicsCanvasJS
.h`). It contains the list of Objective-C headers that
are advertised to consumers of this library


### `MulleGraphicsCanvasJS-provide.h`

This file is generated for the Objective-C or C envelope header (typically
`MulleGraphicsCanvasJS
.h`). It contains the list of C headers that will be
advertised to consumers of this library.


### `objc-deps.inc`

This file contains Objective-C dependency information of this library.
It's updated during a build.


## Internal and External consumption


### `MulleGraphicsCanvasJS-import.h`

Objective-C dependency headers that this project uses are imported via
this file. Dependencies are managed with `mulle-sde dependency`
These dependencies are also available to consumers of this library.


### `MulleGraphicsCanvasJS-include.h`

C dependency and library headers that this project uses are imported via
this file. Dependencies are managed with `mulle-sde dependency`.
Libraries with `mulle-sde library`.
These dependencies are also available to consumers of this library.


## Internal consumption only


### `MulleGraphicsCanvasJS-import-private.h`

Objective-C dependency headers that this project uses privately are imported
via this file.


### `MulleGraphicsCanvasJS-include-private.h`

C dependency and library headers that this project uses privately are imported
via this file.
