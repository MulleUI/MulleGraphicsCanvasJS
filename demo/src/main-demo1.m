//
//  main-canvas.m
//  MulleGraphicsCanvasJS demo
//
//  Headless Canvas 2D demo. It creates a software GLES2 surface through
//  mulle-aex-gl, runs a JavaScript file against the Canvas 2D bridge and
//  writes the resulting frame to canvas.png.
//
//  Run from the demo directory so that "canvas.js" is found:
//
//     mulle-sde -d demo craft
//     mulle-sde -d demo run
//
#define _GNU_SOURCE

#import "import-private.h"

#if defined( __has_include)
# if __has_include( <mulle-aex-gl/gl_es2_impl.h>)
#  include <mulle-aex-gl/gl_es2_impl.h>
#  define HAVE_MULLE_AEX_GL 1
# endif
#endif

#if defined( HAVE_MULLE_AEX_GL)

#include <limits.h>
#include <stdio.h>
#include <stdlib.h>

#define CANVAS_WIDTH   800
#define CANVAS_HEIGHT  600


//
// aex-gl has no window. It owns one software GLES2 framebuffer, sized by the
// surface. A CGContext only wants a backend and a thread from its OS context,
// so this shim is all the demo needs.
//
@interface CanvasDemoSurface : NSObject <UIOSGraphicsContext>
{
   CGPixelSize   _pixelSize;
}

- (instancetype) initWithPixelSize:(CGPixelSize) pixelSize;
- (BOOL) activate;

@end


@implementation CanvasDemoSurface

- (instancetype) initWithPixelSize:(CGPixelSize) pixelSize
{
   _pixelSize = pixelSize;
   return( self);
}


- (UIGraphicsBackend) backend
{
   return( UIGraphicsBackendGLES2);
}


- (NSThread *) activeThread
{
   return( [NSThread currentThread]);
}


- (BOOL) activate
{
   return( aex_gl_es2_context_init( 32, 16, 32,
                                   (int) _pixelSize.width,
                                   (int) _pixelSize.height) == 0);
}

@end


static char   *findScript( char *name)
{
   static char   path[ PATH_MAX];
   char          *candidates[] =
   {
      "%s",
      "canvas.js",
      "../canvas.js",
      "../../canvas.js",
      "demo/canvas.js",
      NULL
   };
   char          **p;
   FILE          *fp;

   for( p = candidates; *p; p++)
   {
      if( *p == candidates[ 0])
         snprintf( path, sizeof( path), *p, name);
      else
         snprintf( path, sizeof( path), "%s", *p);

      fp = fopen( path, "r");
      if( fp)
      {
         fclose( fp);
         return( path);
      }
   }
   return( NULL);
}


int   main( int argc, char *argv[])
{
   CanvasDemoSurface    *surface;
   CGContext            *context;
   MulleJS              *js;
   struct CGFrameInfo   frameInfo;
   struct CGBitmap      bitmap;
   CGColor              background;
   char                 *script;
   int                  rc;

#if defined( DEBUG) && defined( __MULLE_OBJC__)
   mulle_objc_global_check_universe( __MULLE_OBJC_UNIVERSENAME__);
#endif

   script = argc > 1 ? argv[ 1] : "canvas.js";
   script = findScript( script);
   if( ! script)
   {
      fprintf( stderr, "canvas: could not find the JavaScript file\n");
      return( 1);
   }

   rc = 1;
   @autoreleasepool
   {
      surface = [[[CanvasDemoSurface alloc] initWithPixelSize:CGPixelSizeMake( CANVAS_WIDTH,
                                                                               CANVAS_HEIGHT)] autorelease];
      if( ! [surface activate])
      {
         fprintf( stderr, "canvas: could not create a GLES2 surface\n");
         return( 1);
      }

      context = [[[CGContext alloc] initWithOSGraphicsContext:surface
                                              nameUTF8String:"MulleGraphicsCanvasJS-demo"
                                                     shareID:1
                                                     options:UIGraphicsEdgeAntiAliasing |
                                                             UIGraphicsUseStencilStrokes] autorelease];
      if( ! context)
      {
         fprintf( stderr, "canvas: could not create a render context\n");
         return( 1);
      }

      //
      // The names are the bridge between the host objects and the script.
      // `ctx` and `cgContext` both become the Canvas 2D context object.
      //
      js = [MulleJS instance];
      [context fontWithNameUTF8String:"sans"];
      [js setObject:[NSValue valueWithPointer:context]
             forKey:@"ctx"];
      [js setObject:[NSValue valueWithPointer:context]
             forKey:@"cgContext"];
      [js setObject:context
             forKey:@"CGContext"];
      [js setObject:@(CANVAS_WIDTH)
             forKey:@"width"];
      [js setObject:@(CANVAS_HEIGHT)
             forKey:@"height"];

      frameInfo = CGFrameInfoFBMake( CGPixelSizeMake( CANVAS_WIDTH, CANVAS_HEIGHT),
                                     1.0,
                                     1.0);
      [context beginRender:&frameInfo];
      {
         background = CGColorMakeWithRGB( 1.0, 1.0, 1.0);
         CGContextFillRectWithColor( context,
                                     CGRectMake( 0.0, 0.0,
                                                 CANVAS_WIDTH, CANVAS_HEIGHT),
                                     background);
         if( ! [js runScriptFileUTF8String:script])
         {
            fprintf( stderr, "canvas: script failed: %s\n", script);
            [context endRender];
            return( 1);
         }
      }
      [context endRender];

      bitmap = [context readFramebufferBitmap:CGPixelRectMake( 0, 0,
                                                               CANVAS_WIDTH,
                                                               CANVAS_HEIGHT)
                         framebufferBitmapType:CGFramebufferRGBABytes
                                     allocator:NULL];
      if( CGBitmapIsNull( bitmap))
      {
         fprintf( stderr, "canvas: could not read the framebuffer\n");
         return( 1);
      }

      if( CGBitmapWriteToPNGFile( bitmap, "canvas.png") != 0)
      {
         fprintf( stderr, "canvas: could not write canvas.png\n");
         CGBitmapDone( bitmap);
         return( 1);
      }
      CGBitmapDone( bitmap);

      fprintf( stderr, "canvas: wrote canvas.png\n");
      rc = 0;
   }

   return( rc);
}

#else

int   main( int argc, char *argv[])
{
   fprintf( stderr, "canvas: built without mulle-aex-gl support\n");
   return( 1);
}

#endif
