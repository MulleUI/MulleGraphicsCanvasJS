//
//  MulleJS+MulleUI.m
//  MulleGraphicsJS
//
//  Copyright (c) 2021 Nat! - Mulle kybernetiK.
//  All rights reserved.
//
//
//  Redistribution and use in source and binary forms, with or without
//  modification, are permitted provided that the following conditions are met:
//
//  Redistributions of source code must retain the above copyright notice, this
//  list of conditions and the following disclaimer.
//
//  Redistributions in binary form must reproduce the above copyright notice,
//  this list of conditions and the following disclaimer in the documentation
//  and/or other materials provided with the distribution.
//
//  Neither the name of Mulle kybernetiK nor the names of its contributors
//  may be used to endorse or promote products derived from this software
//  without specific prior written permission.
//
//  THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
//  AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
//  IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
//  ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
//  LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
//  CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
//  SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
//  INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
//  CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
//  ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
//  POSSIBILITY OF SUCH DAMAGE.
//
#define _GNU_SOURCE

#import "MulleJS+MulleUI.h"

#import "import-private.h"

#include <MulleGraphicsJS/mulle-js-private.h>
#include <MulleGraphicsJS/mulle-js-math.h>
#include "mulle-js-canvas.h"
#include "mulle-js-canvas-private.h"
#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>


@implementation MulleJS ( MulleUI)

/*
 * The MulleJS object this context belongs to.
 *
 * mujs kept it in its registry under "MulleJS". mquickjs has no registry, but
 * it has the context's opaque pointer, which -[MulleJS init] already set to
 * itself for exactly this purpose -- a hook that needs the bridge back.
 */
static MulleJS   *MulleJS_from_context( JSContext *ctx)
{
   return( (MulleJS *) JS_GetContextOpaque( ctx));
}


struct MulleJSSandbox
{
   JSObjCSendFunc   send;
   void             *send_opaque;
   char             *root;
};


static char   *MulleJS_sandbox_selectors[] =
{
   "automaticEmission",
   "clear",
   "clearsFramebuffer",
   "emit",
   "fps",
   "frame",
   "frameLimit",
   "hold",
   "quit",
   "quitRequested",
   "setAutomaticEmission:",
   "setClearsFramebuffer:",
   "setFrameLimit:",
   "time",
   NULL
};


static BOOL   MulleJS_sandbox_allows_selector( const char *selector)
{
   NSUInteger   i;

   for( i = 0; MulleJS_sandbox_selectors[ i]; i++)
      if( ! strcmp( selector, MulleJS_sandbox_selectors[ i]))
         return( YES);
   return( NO);
}


static JSValue   MulleJS_sandbox_send( JSContext *ctx, JSValue *this_val,
                                       const char *selector, int argc,
                                       JSValue *argv, void *opaque)
{
   struct MulleJSSandbox   *sandbox;

   sandbox = opaque;
   if( ! MulleJS_sandbox_allows_selector( selector))
      return( JS_ThrowTypeError( ctx,
                  "sandbox: selector \"%s\" is not available", selector));

   return( sandbox->send( ctx, this_val, selector, argc, argv,
                          sandbox->send_opaque));
}


static JSValue   MulleJS_sandbox_class_lookup( JSContext *ctx, const char *name,
                                               void *opaque)
{
   (void) opaque;

   return( JS_ThrowTypeError( ctx,
               "sandbox: class \"%s\" is not available", name));
}


static struct MulleJSSandbox   *MulleJS_sandbox_for_context( JSContext *ctx)
{
   JSObjCSendFunc   func;
   void             *opaque;

   func = JS_GetObjCSendFunc( ctx, &opaque);
   if( func != MulleJS_sandbox_send)
      return( NULL);
   return( (struct MulleJSSandbox *) opaque);
}


static BOOL   MulleJS_sandbox_allows_path( JSContext *ctx, char *path)
{
   struct MulleJSSandbox   *sandbox;
   char                    resolved[ PATH_MAX];
   size_t                  rootlen;

   sandbox = MulleJS_sandbox_for_context( ctx);
   if( ! sandbox)
      return( YES);

   if( ! path || ! *path)
      return( NO);
   if( ! realpath( path, resolved))
      return( NO);

   rootlen = strlen( sandbox->root);
   if( rootlen == 1 && sandbox->root[ 0] == '/')
      return( YES);
   if( strncmp( resolved, sandbox->root, rootlen))
      return( NO);
   return( resolved[ rootlen] == '/' || resolved[ rootlen] == 0);
}


static void   MulleJS_sandbox_remove_global( JSContext *ctx, char *name)
{
   JS_SetPropertyStr( ctx, JS_GetGlobalObject( ctx), name, JS_UNDEFINED);
}


//
// we want "image name" and repetition optionally
//
static JSValue   MulleJS_loadImage( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   char                    *s;
   NSString                *key;
   MulleJS                 *self;
   id                      image;
   id <CGBitmapDrawable>   drawable;
   CGContext               *context;
   char                    *repetition;
   NSUInteger              textureFlags;
   CGSize                  size;
   CGImage                 *cgImage;
   JSValue                  object;

   self = MulleJS_from_context( ctx);
   if( ! self)
      return( mulle_js_type_error( ctx, "loadImage: no MulleJS object for this context"));

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( ! s)
      return( JS_UNDEFINED);

   repetition = mulle_js_copy_argument( ctx, argc, argv, 1);
   textureFlags = mulle_js_parse_repetition( repetition, 0);
   mulle_free( repetition);

   context = [self objectForKey:@"CGContext"];

   //
   // A name is either a key the host registered, or a path to a file. The file
   // is read here, through CGImage, and stays in the object store under its
   // path afterwards: the frame script of a render loop calls loadImage() on
   // every frame, and that has to be a lookup and not a decode.
   //
   //
   // image stays plain id: CGBitmapDrawable is a mixin below CGDrawable and
   // does not declare the NSObject methods isKindOfClass: and
   // conformsToProtocol:. The protocol-qualified drawable is used only for
   // the methods the mixin does declare.
   //
   key   = @( s);
   image = [self objectForKey:key];
   if( image && [image isKindOfClass:[CGImage class]] &&
       [(CGImage *) image textureFlags] != textureFlags)
   {
      // the same file with other repetition, the stored image can not serve it
      image = nil;
   }

   if( ! image)
   {
      if( ! MulleJS_sandbox_allows_path( ctx, s))
      {
         fprintf( stderr,
                  "loadImage: \"%s\" is outside the sandbox root\n", s);
         mulle_free( s);
         return( JS_UNDEFINED);
      }

      image = [CGImage imageWithContentsOfFileUTF8String:s
                                            textureFlags:textureFlags
                                                 context:context];
      if( image)
      {
         [self setObject:(id <NSObject>) image
                  forKey:key];
      }
   }

   if( ! [image conformsToProtocol:@protocol( CGBitmapDrawable)])
   {
      fprintf( stderr, "loadImage: could not load \"%s\"\n", s);
      mulle_free( s);
      return( JS_UNDEFINED);
   }

   drawable = (id <CGBitmapDrawable>) image;
   cgImage  = [drawable cgImageWithContext:context
                              textureFlags:textureFlags];
   if( cgImage == nil)
   {
      fprintf( stderr, "Could not make a texture out of \"%s\" with flags %ld\n",
                        s, (long) textureFlags);
      mulle_free( s);
      return( JS_UNDEFINED);
   }

   // TODO: why do we need to push textureFlags here ?
   size   = [drawable size];
   object = mulle_js_push_CGImage( ctx,
                                   (int) [cgImage textureID],
                                   size.width,
                                   size.height,
                                   (int) [cgImage textureFlags]);
   if( ! JS_IsException( object))
      JS_SetOpaque( ctx, object, cgImage);
   // the name was only needed for the lookup and the error messages; the
   // image is kept in the object store under its own key
   mulle_free( s);
   return( object);
}


//
// we want "fontpath" and a name to select it by in ctx.font, optionally
//
// The file is read by the layout context, through the backend's font function
// table (FreeType for Cairo), and remembered in its font map under the name.
// A frame script that calls loadFont() on every frame therefore finds the font
// in the map and does not read the file again.
//
// The name is returned, because that is what `ctx.font = "48px <name>"` picks
// afterwards. undefined means the file could not be read.
//
static JSValue   MulleJS_loadFont( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   char        *s;
   char        *name;
   MulleJS     *self;
   CGContext   *context;
   id          font;
   JSValue     rval;

   self = MulleJS_from_context( ctx);
   if( ! self)
      return( mulle_js_type_error( ctx, "loadFont: no MulleJS object for this context"));

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( ! s)
      return( JS_UNDEFINED);

   name = mulle_js_copy_argument( ctx, argc, argv, 1);
   if( ! name)
      name = s;

   if( ! MulleJS_sandbox_allows_path( ctx, s))
   {
      fprintf( stderr,
               "loadFont: \"%s\" is outside the sandbox root\n", s);
      if( name != s)
         mulle_free( name);
      mulle_free( s);
      return( JS_UNDEFINED);
   }

   context = [self objectForKey:@"CGContext"];
   font    = [context fontWithContentsOfFileWithFileRepresentationString:s
                                                   fontNameUTF8String:name
                                                            faceIndex:0];
   if( ! font)
   {
      fprintf( stderr, "loadFont: could not load \"%s\"\n", s);
      if( name != s)
         mulle_free( name);
      mulle_free( s);
      return( JS_UNDEFINED);
   }

   rval = JS_NewString( ctx, name);
   if( name != s)
      mulle_free( name);
   mulle_free( s);
   return( rval);
}


//
// The value an "objectForKey:" result becomes in JavaScript. It used to push it
// onto the mujs stack; it returns it now.
//
- (JSValue) jsValueForValue:(id) value
                     forKey:(NSString *) key
{
   JSContext   *ctx = _state;
   JSValue      ud;

   // special JS for properties
   // `cgContext` is the historical key other hosts register; keep it working
   // while the generator and new scripts use `ctx`
   if( [key isEqualToString:@"ctx"] || [key isEqualToString:@"cgContext"])
   {
      return( mulle_js_push_CGContext( ctx,
                                       [value pointerValue],
                                       [[self objectForKey:@"width"] doubleValue],
                                       [[self objectForKey:@"height"] doubleValue]));
   }

   if( [key isEqualToString:@"background"])
   {
      CGColor   color;

      [value getBytes:&color];

      // value is a NSValue of CGColor
      ud = mulle_js_push_CGColor( ctx, color);
      if( ! JS_IsException( ud))
         JS_SetPropertyStr( ctx, JS_GetGlobalObject( ctx), "background", ud);
      return( ud);
   }

   // wrap as generic 'id' object, which is what the ObjC bridge reads back
   ud = JS_NewObjectClassUser( ctx, MULLE_JS_ID_USERDATA_CLASS, 0);
   if( ! JS_IsException( ud))
      JS_SetOpaque( ctx, ud, (void *) value);
   return( ud);
}


static JSValue   MulleJS_objectForKey( JSContext *ctx, JSValue *this_val, int argc, JSValue *argv)
{
   char       *s;
   NSString   *key;
   char       *type;
   id         value;
   MulleJS    *self;

   self = MulleJS_from_context( ctx);
   if( ! self)
      return( mulle_js_type_error( ctx, "$: no MulleJS object for this context"));

   s = mulle_js_copy_argument( ctx, argc, argv, 0);
   if( ! s)
      return( JS_UNDEFINED);

   key   = @( s);
   mulle_free( s);
   value = [self objectForKey:key];
   if( ! value)
      return( JS_UNDEFINED);

   if( [value isKindOfClass:[NSValue class]])
   {
      type  = [value objCType];
      switch( *type)
      {
      case _C_SEL       :
      case _C_CHR       :
      case _C_BOOL      :
      case _C_UCHR      :
      case _C_SHT       :
      case _C_USHT      :
      case _C_INT       :
      case _C_UINT      :
      case _C_LNG       :
      case _C_ULNG      :
      case _C_LNG_LNG   :
      case _C_ULNG_LNG  :
      case _C_FLT       :
      case _C_DBL       :
#ifdef _C_LNG_DBL
      case _C_LNG_DBL   :
#endif
         return( JS_NewFloat64( ctx, [value doubleValue]));
      }
   }

   return( [self jsValueForValue:value
                          forKey:key]);
}


// @property( assign) NSUInteger  value;
// @property( retain) id          other;
MULLE_OBJC_DEPENDS_ON_CATEGORY( MulleJS, Math);

// - (id) method:(id) other;
- (void) includeJavaScript
{
   JSContext   *ctx = _state;

   mulle_js_define_global_function( ctx, MulleJS_loadImage, "loadImage", 1);
   mulle_js_define_global_function( ctx, MulleJS_loadFont, "loadFont", 1);
   mulle_js_define_global_function( ctx, MulleJS_objectForKey, "$", 1);

   mulle_js_init_cgcontext_global( ctx);
}


- (BOOL) enableSandboxWithRootUTF8String:(char *) root
{
   struct MulleJSSandbox   *sandbox;
   char                    cwd[ PATH_MAX];
   char                    resolved[ PATH_MAX];
   char                    *copy;
   JSObjCSendFunc          send;
   size_t                  len;
   void                    *opaque;

   if( ! _state)
      return( NO);

   send = JS_GetObjCSendFunc( _state, &opaque);
   if( send == MulleJS_sandbox_send)
      return( YES);
   if( ! send)
   {
      fprintf( stderr, "sandbox: Objective-C bridge is not available\n");
      return( NO);
   }

   if( ! root)
   {
      if( ! getcwd( cwd, sizeof( cwd)))
         return( NO);
      root = cwd;
   }

   if( ! realpath( root, resolved))
   {
      fprintf( stderr, "sandbox: could not resolve root \"%s\"\n", root);
      return( NO);
   }

   // trim trailing slash, but keep "/" itself
   len = strlen( resolved);
   while( len > 1 && resolved[ len - 1] == '/')
      resolved[ --len] = 0;

   copy = strdup( resolved);
   if( ! copy)
      return( NO);

   sandbox = calloc( 1, sizeof( struct MulleJSSandbox));
   if( ! sandbox)
   {
      free( copy);
      return( NO);
   }

   sandbox->send        = send;
   sandbox->send_opaque = opaque;
   sandbox->root        = copy;

   JS_SetObjCSendFunc( _state, MulleJS_sandbox_send, sandbox);
   JS_SetObjCClassLookupFunc( _state, MulleJS_sandbox_class_lookup, NULL);

   MulleJS_sandbox_remove_global( _state, "objc");
   MulleJS_sandbox_remove_global( _state, "objc_call");
   MulleJS_sandbox_remove_global( _state, "objc_get_class");
   MulleJS_sandbox_remove_global( _state, "objc_register_selector");
   MulleJS_sandbox_remove_global( _state, "objc_add_method");

   return( YES);
}

@end
