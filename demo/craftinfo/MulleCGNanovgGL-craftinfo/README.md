# MulleCGNanovgGL-craftinfo

Craftinfo for mulle-sde to build [MulleCGNanovgGL](//github.com/<|GITHUB_USER|>/MulleCGNanovgGL)

``` bash
mulle-sde dependency add --github <|GITHUB_USER|> MulleCGNanovgGL
mulle-sde dependency mark MulleCGNanovgGL singlephase
# mulle-sde dependency set MulleCGNanovgGL aliases MulleCGNanovgGL-other
# mulle-sde dependency set MulleCGNanovgGL include MulleCGNanovgGL-other.h
# mulle-sde environment --global set MULLE_CRAFT_USE_SCRIPTS MulleCGNanovgGL-build
```

## Tips

* If you want to define `CFLAGS` use `definition/set/append/CFLAGS` instead of `definition/set/CFLAGS` so that you can still add flags with the environment variable `CFLAGS`. Or use `mulle-sde dependency craftinfo  set --append MulleCGNanovgGL CFLAGS "-DX=0`
* use `CPPFLAGS` instead of `CFLAGS` to match C++, C and Objective-C
* you can use `definition/set/append0` to append a string without an intervening space
* you can use `definition/set/remove` to remove a definition
