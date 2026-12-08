/**
 * AccentPalette
 *
 * The Nocturne kit's ACCENT ADAPTER: turns one host brand colour (`settings.styling.accent`)
 * into the full set of accent tokens the Nocturne kit reads, for both light and dark mode, and
 * returns them as a small block of CSS. LoginService.resolveTheme() publishes it as
 * `prc.theme.accentCss` and layouts/Main.cfm prints it in a `<style data-login-accent>` tag,
 * after the kit and any palette, so it wins over both.
 *
 * Ported from CaffeineCMS (models/theme/AccentPalette.cfc) so the login screens and the CMS
 * admin turn the same brand colour into the same ramp. Keep the maths in step with that copy.
 * Mapped in WireBox as `AccentPalette@cblogin`; a host may call it too.
 *
 * Why this runs on the server and not in CSS (color-mix / relative colours):
 *  - the text colour that sits ON the accent (`--ntn-accent-fg`) must be chosen by real WCAG
 *    contrast, and the lighter/darker stops are nudged until they meet a contrast floor against
 *    the surfaces they sit on. CSS can do neither;
 *  - the output is plain hex computed from numbers, so the host's input string is never echoed
 *    into the page (no CSS injection path);
 *  - it is testable with fixed inputs on all three engines.
 *
 * Colour maths: sRGB <-> OKLab <-> OKLCH (Bjorn Ottosson's matrices). java.lang.Math does the
 * powers, cube roots and trig so every engine computes the same doubles; BoxLang's default
 * BigDecimal arithmetic and negative cube roots are exactly what that avoids.
 */
component singleton accessors="true" {

    /**
     * Stops of the Nocturne accent ramp, as offsets from the 600 stop (the host's colour itself):
     * lightness difference and chroma ratio, measured from Nocturne's own violet ramp. Keys are
     * quoted strings on purpose: a bare numeric struct key is not portable across engines.
     */
    variables._DARK_STOPS = structNew( "ordered" );
    variables._DARK_STOPS[ "100" ] = { "dl": 0.382, "cr": 0.17 };
    variables._DARK_STOPS[ "200" ] = { "dl": 0.312, "cr": 0.34 };
    variables._DARK_STOPS[ "300" ] = { "dl": 0.221, "cr": 0.53 };
    variables._DARK_STOPS[ "400" ] = { "dl": 0.168, "cr": 0.65 };
    variables._DARK_STOPS[ "500" ] = { "dl": 0.064, "cr": 0.89 };
    variables._DARK_STOPS[ "600" ] = { "dl": 0,     "cr": 1 };
    variables._DARK_STOPS[ "700" ] = { "dl": -0.069, "cr": 0.95 };
    variables._DARK_STOPS[ "900" ] = { "dl": -0.273, "cr": 0.48 };

    // Light mode re-darkens the stops that are used as TEXT on light surfaces.
    variables._LIGHT_STOPS = structNew( "ordered" );
    variables._LIGHT_STOPS[ "100" ] = { "dl": 0.411,  "cr": 0.10 };
    variables._LIGHT_STOPS[ "200" ] = { "dl": -0.051, "cr": 0.98 };
    variables._LIGHT_STOPS[ "300" ] = { "dl": -0.069, "cr": 0.95 };
    variables._LIGHT_STOPS[ "400" ] = { "dl": 0,      "cr": 1 };

    // The surfaces text-coloured stops must stay readable on (Nocturne's own values).
    variables._LIGHT_SURFACES = [ "##FFFFFF", "##F6F7F9" ];
    variables._DARK_SURFACE   = "##0F1217";

    variables._jm = createObject( "java", "java.lang.Math" );


    /**
     * init
     * Standard WireBox constructor.
     */
    function init() {
        return this;
    }


    /**
     * isValidSeed
     * True when the value is an accepted brand colour: `#rgb`, `#rrggbb`, or a strict
     * `oklch(L C H)` with no extras. Everything else (keywords, rgb(), var(), 8-digit hex, CSS
     * escapes, line breaks) is rejected, because the result feeds an inline style tag.
     *
     * @seed The host-supplied colour string.
     */
    boolean function isValidSeed( required string seed ) {
        return !structIsEmpty( parseSeed( arguments.seed ) );
    }


    /**
     * tokensFor
     * The CSS that re-colours the Nocturne kit's accent for both modes, or "" for an invalid seed.
     * The kit's tokens keep the "ntn" prefix (built with tokenPrefix "ntn"), and the rules are scoped
     * to the <html data-theme-name data-theme> attributes the login layout always prints, which
     * also makes them more specific than the kit and palette rules they override.
     *
     * @seed    The host brand colour (see isValidSeed()).
     * @options Reserved for kit options; unused by this adapter.
     */
    string function tokensFor( required string seed, struct options = {} ) {

        var anchor = parseSeed( arguments.seed );
        if ( structIsEmpty( anchor ) ) {
            return "";
        }

        var dark  = rampFor( anchor = anchor, stops = variables._DARK_STOPS, mode = "dark" );
        var light = rampFor( anchor = anchor, stops = variables._LIGHT_STOPS, mode = "light" );
        var fg    = foregroundFor( anchor = anchor, ramp = dark );

        // Nocturne 1.6+ derives every accent tint (soft fills, lines, glow, focus ring) from the
        // 500 stop with color-mix(), so the ramp and the ink are all a brand needs to set.
        var decls = [];
        for ( var stop in dark ) {
            decls.append( "--ntn-accent-#stop#:#dark[ stop ]#" );
        }
        decls.append( "--ntn-accent-fg:#fg#" );
        // A dark ink needs dark check/radio art too; Nocturne ships it as the -ink variants.
        if ( fg != "##ffffff" ) {
            decls.append( "--ntn-check-mark:var(--ntn-check-mark-ink)" );
            decls.append( "--ntn-check-dash:var(--ntn-check-dash-ink)" );
        }

        var lightDecls = [];
        for ( var lightStop in light ) {
            lightDecls.append( "--ntn-accent-#lightStop#:#light[ lightStop ]#" );
        }

        return ":root[data-theme-name][data-theme]{#arrayToList( decls, ';' )#}"
             & ":root[data-theme-name][data-theme=""light""]{#arrayToList( lightDecls, ';' )#}";

    }


    /**
     * contrastRatio
     * The WCAG 2 contrast ratio between two hex colours (1 to 21).
     *
     * @hexA A colour like "#ffffff".
     * @hexB A colour like "#0f1217".
     */
    numeric function contrastRatio( required string hexA, required string hexB ) {
        var la = relativeLuminance( hexToRgb( arguments.hexA ) );
        var lb = relativeLuminance( hexToRgb( arguments.hexB ) );
        return ( max( la, lb ) + 0.05 ) / ( min( la, lb ) + 0.05 );
    }


    /**
     * oklchOf
     * The OKLCH coordinates of a hex colour, as { "l", "c", "h" }. Exposed for specs.
     *
     * @hex A colour like "#7c3aed".
     */
    struct function oklchOf( required string hex ) {
        return rgbToOklch( hexToRgb( arguments.hex ) );
    }


    /* ── Parsing ─────────────────────────────────────────────────────────────── */

    /**
     * parseSeed
     * The seed as OKLCH { "l", "c", "h" }, or {} when it is not an accepted colour.
     *
     * @seed The raw host string.
     */
    private struct function parseSeed( required string seed ) {

        var raw = trim( arguments.seed );

        if ( reFind( "^##([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$", raw ) ) {
            return rgbToOklch( hexToRgb( raw ) );
        }

        var m = reFindNoCase(
            "^oklch\(\s*([0-9]*\.?[0-9]+)(%?)\s+([0-9]*\.?[0-9]+)\s+([0-9]*\.?[0-9]+)(deg)?\s*\)$",
            raw, 1, true
        );
        if ( m.pos[ 1 ] ) {
            var lightness = val( mid( raw, m.pos[ 2 ], m.len[ 2 ] ) );
            if ( m.len[ 3 ] ) {
                lightness = lightness / 100;
            }
            var chroma = val( mid( raw, m.pos[ 4 ], m.len[ 4 ] ) );
            var hue    = val( mid( raw, m.pos[ 5 ], m.len[ 5 ] ) );
            if ( lightness < 0 || lightness > 1 || chroma > 0.5 || hue > 360 ) {
                return {};
            }
            return { "l": lightness, "c": chroma, "h": hue };
        }

        return {};

    }


    /* ── Ramp ────────────────────────────────────────────────────────────────── */

    /**
     * rampFor
     * One mode's accent stops as { "100": "#hex", ... }, anchored on the seed and nudged to meet
     * the contrast floors for text-coloured stops.
     *
     * @anchor The seed in OKLCH.
     * @stops  The stop table (dark or light).
     * @mode   "dark" or "light": which surfaces the floors are measured against.
     */
    private struct function rampFor( required struct anchor, required struct stops, required string mode ) {

        var ramp = structNew( "ordered" );

        for ( var stop in arguments.stops ) {
            var spec      = arguments.stops[ stop ];
            var lightness = clampNumber( arguments.anchor.l + spec.dl, 0.15, 0.97 );
            var hex       = oklchToHex( lightness = lightness, chroma = arguments.anchor.c * spec.cr, hue = arguments.anchor.h );

            // Stops used as text must stay readable. Step lightness 0.01 at a time (max 60 steps).
            var floor = floorFor( stop = stop, mode = arguments.mode );
            if ( floor > 0 ) {
                var guard = 0;
                while ( !meetsFloor( hex = hex, floor = floor, mode = arguments.mode ) && guard < 60 ) {
                    lightness = clampNumber( lightness + ( arguments.mode == "light" ? -0.01 : 0.01 ), 0.05, 0.99 );
                    hex       = oklchToHex( lightness = lightness, chroma = arguments.anchor.c * spec.cr, hue = arguments.anchor.h );
                    guard++;
                }
            }

            ramp[ stop ] = hex;
        }

        return ramp;

    }


    /**
     * floorFor
     * The minimum contrast a stop must reach in a mode (0 = no floor).
     *
     * @stop The stop name ("200").
     * @mode "dark" or "light".
     */
    private numeric function floorFor( required string stop, required string mode ) {
        if ( listFind( "200,300", arguments.stop ) ) {
            return 4.5;
        }
        if ( arguments.mode == "light" && arguments.stop == "400" ) {
            return 3;
        }
        return 0;
    }


    /**
     * meetsFloor
     * True when `hex` reaches `floor` against every surface of the mode.
     *
     * @hex   The candidate colour.
     * @floor The minimum contrast ratio.
     * @mode  "dark" or "light".
     */
    private boolean function meetsFloor( required string hex, required numeric floor, required string mode ) {
        if ( arguments.mode == "dark" ) {
            return contrastRatio( arguments.hex, variables._DARK_SURFACE ) >= arguments.floor;
        }
        for ( var surface in variables._LIGHT_SURFACES ) {
            if ( contrastRatio( arguments.hex, surface ) < arguments.floor ) {
                return false;
            }
        }
        return true;
    }


    /**
     * foregroundFor
     * The ink for text and marks sitting ON the accent: white when it reads well enough (4.5:1)
     * on the 600 stop, otherwise whichever of white or a near-black shade of the accent reads better.
     *
     * @anchor The seed in OKLCH.
     * @ramp   The dark-mode ramp (for the 600 stop).
     */
    private string function foregroundFor( required struct anchor, required struct ramp ) {
        var solid = arguments.ramp[ "600" ];
        if ( contrastRatio( "##ffffff", solid ) >= 4.5 ) {
            return "##ffffff";
        }
        var ink = oklchToHex( lightness = 0.15, chroma = arguments.anchor.c * 0.48, hue = arguments.anchor.h );
        return ( contrastRatio( ink, solid ) > contrastRatio( "##ffffff", solid ) ? ink : "##ffffff" );
    }


    /* ── Colour space conversion ─────────────────────────────────────────────── */

    /**
     * hexToRgb
     * A hex colour (#rgb or #rrggbb) as { "r", "g", "b" } in 0-1.
     *
     * @hex The colour.
     */
    private struct function hexToRgb( required string hex ) {
        var digits = replace( arguments.hex, "##", "", "all" );
        if ( len( digits ) == 3 ) {
            digits = mid( digits, 1, 1 ) & mid( digits, 1, 1 ) & mid( digits, 2, 1 ) & mid( digits, 2, 1 ) & mid( digits, 3, 1 ) & mid( digits, 3, 1 );
        }
        return {
            "r": inputBaseN( mid( digits, 1, 2 ), 16 ) / 255,
            "g": inputBaseN( mid( digits, 3, 2 ), 16 ) / 255,
            "b": inputBaseN( mid( digits, 5, 2 ), 16 ) / 255
        };
    }


    /**
     * rgbToOklch
     * sRGB (0-1) to OKLCH.
     *
     * @rgb { "r", "g", "b" }.
     */
    private struct function rgbToOklch( required struct rgb ) {

        var r = toLinear( arguments.rgb.r );
        var g = toLinear( arguments.rgb.g );
        var b = toLinear( arguments.rgb.b );

        var lc = cubeRoot( 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b );
        var mc = cubeRoot( 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b );
        var sc = cubeRoot( 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b );

        var labL = 0.2104542553 * lc + 0.7936177850 * mc - 0.0040720468 * sc;
        var labA = 1.9779984951 * lc - 2.4285922050 * mc + 0.4505937099 * sc;
        var labB = 0.0259040371 * lc + 0.7827717662 * mc - 0.8086757660 * sc;

        var chroma = variables._jm.sqrt( javaCast( "double", labA * labA + labB * labB ) );
        var hue    = variables._jm.toDegrees( variables._jm.atan2( javaCast( "double", labB ), javaCast( "double", labA ) ) );
        if ( hue < 0 ) {
            hue += 360;
        }

        return { "l": labL, "c": chroma, "h": hue };

    }


    /**
     * oklchToHex
     * OKLCH to a "#rrggbb" colour, reducing chroma until it fits the sRGB gamut.
     *
     * @lightness OKLCH L (0-1).
     * @chroma    OKLCH C.
     * @hue       OKLCH H in degrees.
     */
    private string function oklchToHex( required numeric lightness, required numeric chroma, required numeric hue ) {

        var c   = arguments.chroma;
        var rgb = oklchToLinear( lightness = arguments.lightness, chroma = c, hue = arguments.hue );

        if ( !inGamut( rgb ) ) {
            // Binary search the largest chroma that fits.
            var lo = 0;
            var hi = c;
            for ( var i = 1; i <= 20; i++ ) {
                var probe = ( lo + hi ) / 2;
                if ( inGamut( oklchToLinear( lightness = arguments.lightness, chroma = probe, hue = arguments.hue ) ) ) {
                    lo = probe;
                } else {
                    hi = probe;
                }
            }
            rgb = oklchToLinear( lightness = arguments.lightness, chroma = lo, hue = arguments.hue );
        }

        return "##" & hexByte( fromLinear( rgb.r ) ) & hexByte( fromLinear( rgb.g ) ) & hexByte( fromLinear( rgb.b ) );

    }


    /**
     * oklchToLinear
     * OKLCH to LINEAR sRGB { "r", "g", "b" } (may be out of 0-1 when out of gamut).
     *
     * @lightness OKLCH L.
     * @chroma    OKLCH C.
     * @hue       OKLCH H in degrees.
     */
    private struct function oklchToLinear( required numeric lightness, required numeric chroma, required numeric hue ) {

        var rad  = variables._jm.toRadians( javaCast( "double", arguments.hue ) );
        var labA = arguments.chroma * variables._jm.cos( rad );
        var labB = arguments.chroma * variables._jm.sin( rad );

        var lc = arguments.lightness + 0.3963377774 * labA + 0.2158037573 * labB;
        var mc = arguments.lightness - 0.1055613458 * labA - 0.0638541728 * labB;
        var sc = arguments.lightness - 0.0894841775 * labA - 1.2914855480 * labB;

        var l3 = lc * lc * lc;
        var m3 = mc * mc * mc;
        var s3 = sc * sc * sc;

        return {
            "r":  4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
            "g": -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
            "b": -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
        };

    }


    /**
     * inGamut
     * True when every linear channel is within 0-1 (a tiny tolerance for rounding).
     *
     * @rgb Linear sRGB.
     */
    private boolean function inGamut( required struct rgb ) {
        var eps = 0.0001;
        return arguments.rgb.r >= -eps && arguments.rgb.r <= 1 + eps
            && arguments.rgb.g >= -eps && arguments.rgb.g <= 1 + eps
            && arguments.rgb.b >= -eps && arguments.rgb.b <= 1 + eps;
    }


    /**
     * toLinear
     * One sRGB channel (0-1) to linear light.
     *
     * @channel The gamma-encoded channel.
     */
    private numeric function toLinear( required numeric channel ) {
        if ( arguments.channel <= 0.04045 ) {
            return arguments.channel / 12.92;
        }
        return variables._jm.pow( javaCast( "double", ( arguments.channel + 0.055 ) / 1.055 ), javaCast( "double", 2.4 ) );
    }


    /**
     * fromLinear
     * One linear channel back to gamma-encoded sRGB (0-1), clamped.
     *
     * @channel The linear channel.
     */
    private numeric function fromLinear( required numeric channel ) {
        var c = clampNumber( arguments.channel, 0, 1 );
        if ( c <= 0.0031308 ) {
            return 12.92 * c;
        }
        return 1.055 * variables._jm.pow( javaCast( "double", c ), javaCast( "double", 1 / 2.4 ) ) - 0.055;
    }


    /**
     * relativeLuminance
     * WCAG relative luminance of a gamma-encoded sRGB colour.
     *
     * @rgb { "r", "g", "b" } in 0-1.
     */
    private numeric function relativeLuminance( required struct rgb ) {
        return 0.2126 * toLinear( arguments.rgb.r ) + 0.7152 * toLinear( arguments.rgb.g ) + 0.0722 * toLinear( arguments.rgb.b );
    }


    /**
     * cubeRoot
     * Real cube root (negative inputs stay negative).
     *
     * @value Any number.
     */
    private numeric function cubeRoot( required numeric value ) {
        return variables._jm.cbrt( javaCast( "double", arguments.value ) );
    }


    /**
     * hexByte
     * A 0-1 channel as two lowercase hex digits.
     *
     * @channel The gamma-encoded channel.
     */
    private string function hexByte( required numeric channel ) {
        var n = round( clampNumber( arguments.channel, 0, 1 ) * 255 );
        return right( "0" & lcase( formatBaseN( n, 16 ) ), 2 );
    }


    /**
     * clampNumber
     * `value` limited to the range lo-hi.
     *
     * @value The number.
     * @lo    Lower bound.
     * @hi    Upper bound.
     */
    private numeric function clampNumber( required numeric value, required numeric lo, required numeric hi ) {
        return min( max( arguments.value, arguments.lo ), arguments.hi );
    }

}
