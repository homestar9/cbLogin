/**
 * AccentPaletteTest
 * Unit tests for models/AccentPalette.cfc, the Nocturne kit's accent adapter: one host brand
 * colour in, the kit's accent tokens (both modes) out, as CSS for an inline <style>. Ported
 * with the component from CaffeineCMS; keep the two in step.
 *
 * What is locked here:
 *  - input: #rgb, #rrggbb and strict oklch() are accepted; anything that could smuggle CSS into
 *    the inline style tag is rejected (and yields "" rather than partial output);
 *  - the ramp: the seed IS the 600 stop, stops run light-to-dark, text-coloured stops meet their
 *    WCAG floors against the surfaces they sit on;
 *  - the foreground: white on a dark accent, a dark ink on a light one (with dark check marks);
 *  - the output: hex values (plus Nocturne's own -ink check art) only, scoped to the layout's theme
 *    attributes, never echoing the input. The tints are left to Nocturne (1.6+ derives them
 *    from the 500 stop), so the adapter must not emit them.
 *
 * AccentPalette is a SINGLETON with no dependencies, so createMock().init() gives a fresh one.
 */
component extends="tests.resources.BaseUnitSpec" {

    function run(){

        describe( "AccentPalette", function(){

            beforeEach( function(){
                variables.palette = createMock( "cblogin.models.AccentPalette" ).init();
            } );

            describe( "seed validation", function(){

                it( "accepts ##rgb, ##rrggbb and strict oklch()", function(){
                    expect( palette.isValidSeed( "##7c3aed" ) ).toBeTrue();
                    expect( palette.isValidSeed( "##7C3" ) ).toBeTrue();
                    expect( palette.isValidSeed( "  ##17a873  " ) ).toBeTrue();
                    expect( palette.isValidSeed( "oklch(0.54 0.25 293)" ) ).toBeTrue();
                    expect( palette.isValidSeed( "oklch(54% 0.25 293deg)" ) ).toBeTrue();
                } );

                it( "rejects everything else, including injection attempts", function(){
                    var bad = [
                        "", "red", "##1234", "##12345678", "rgb(1,2,3)", "var(--x)",
                        "##fff;}</style><script>alert(1)</script>",
                        "oklch(0.5 0.1 200) url(x)",
                        "\3c style",
                        "##fff" & chr( 10 ) & "}",
                        "oklch(1.5 0.1 200)",
                        "oklch(0.5 0.9 200)"
                    ];
                    for ( var value in bad ) {
                        expect( palette.isValidSeed( value ) ).toBeFalse( "should reject [#value#]" );
                        expect( palette.tokensFor( value ) ).toBe( "", "tokensFor should be empty for [#value#]" );
                    }
                } );

            } );

            describe( "the generated ramp", function(){

                it( "anchors the 600 stop on the seed colour", function(){
                    var css = palette.tokensFor( "##7c3aed" );
                    expect( css ).toInclude( "--ntn-accent-600:##7c3aed" );
                } );

                it( "emits every dark stop, the foreground and the light-mode overrides", function(){
                    var css = palette.tokensFor( "##7c3aed" );
                    for ( var stop in [ "100", "200", "300", "400", "500", "600", "700", "900" ] ) {
                        expect( css ).toInclude( "--ntn-accent-#stop#:##" );
                    }
                    expect( css ).toInclude( "--ntn-accent-fg:##" );
                    expect( css ).toInclude( ":root[data-theme-name][data-theme=""light""]{" );
                } );

                it( "leaves the tints to Nocturne, which derives them from the 500 stop", function(){
                    var css = palette.tokensFor( "##7c3aed" );
                    for ( var token in [ "accent-soft", "accent-soft-hover", "accent-softer", "accent-glow", "accent-line", "accent-line-strong", "focus-ring" ] ) {
                        expect( css ).notToInclude( "--ntn-#token#:" );
                    }
                } );

                it( "reproduces Nocturne's own violet ramp from its 600 stop", function(){
                    // Nocturne src/tokens/colors.css, dark mode (unchanged since 1.5).
                    var nocturne = {
                        "100": "##E9E0FF", "200": "##D4C4FF", "300": "##B9A0FC", "400": "##A78BFA",
                        "500": "##8B5CF6", "600": "##7C3AED", "700": "##6427D1", "900": "##2A1259"
                    };
                    var stops = darkStops( palette.tokensFor( "##7c3aed" ) );
                    for ( var stop in nocturne ) {
                        var want = palette.oklchOf( nocturne[ stop ] );
                        var got  = palette.oklchOf( stops[ stop ] );
                        // Lightness within 0.03 and chroma within 0.035: visually the same step.
                        expect( abs( got.l - want.l ) ).toBeLTE( 0.03, "stop #stop# lightness: got #stops[ stop ]#, Nocturne #nocturne[ stop ]#" );
                        expect( abs( got.c - want.c ) ).toBeLTE( 0.035, "stop #stop# chroma: got #stops[ stop ]#, Nocturne #nocturne[ stop ]#" );
                    }
                } );

                it( "runs light to dark across the dark-mode stops", function(){
                    var stops = darkStops( palette.tokensFor( "##17a873" ) );
                    var previous = 2;
                    for ( var stop in [ "100", "200", "300", "400", "500", "600", "700", "900" ] ) {
                        var lightness = palette.oklchOf( stops[ stop ] ).l;
                        expect( lightness ).toBeLT( previous, "stop #stop# should be darker than the one before" );
                        previous = lightness;
                    }
                } );

                it( "keeps text-coloured stops readable on dark surfaces (4.5:1)", function(){
                    for ( var seed in [ "##7c3aed", "##17a873", "##facc15", "##1d4ed8", "##ca3f22" ] ) {
                        var stops = darkStops( palette.tokensFor( seed ) );
                        for ( var stop in [ "200", "300" ] ) {
                            expect( palette.contrastRatio( stops[ stop ], "##0F1217" ) ).toBeGTE( 4.5, "#seed# dark #stop#" );
                        }
                    }
                } );

                it( "keeps text-coloured stops readable on light surfaces (4.5:1, 3:1 for 400)", function(){
                    for ( var seed in [ "##7c3aed", "##17a873", "##facc15", "##1d4ed8", "##ca3f22" ] ) {
                        var stops = lightStops( palette.tokensFor( seed ) );
                        for ( var surface in [ "##FFFFFF", "##F6F7F9" ] ) {
                            expect( palette.contrastRatio( stops[ "200" ], surface ) ).toBeGTE( 4.5, "#seed# light 200" );
                            expect( palette.contrastRatio( stops[ "300" ], surface ) ).toBeGTE( 4.5, "#seed# light 300" );
                            expect( palette.contrastRatio( stops[ "400" ], surface ) ).toBeGTE( 3, "#seed# light 400" );
                        }
                    }
                } );

            } );

            describe( "the foreground ink", function(){

                it( "is white on a dark accent", function(){
                    expect( palette.tokensFor( "##7c3aed" ) ).toInclude( "--ntn-accent-fg:##ffffff" );
                } );

                it( "is a dark ink on a light accent, with Nocturne's dark check art", function(){
                    var css = palette.tokensFor( "##17a873" );
                    expect( css ).notToInclude( "--ntn-accent-fg:##ffffff" );
                    expect( css ).toInclude( "--ntn-check-mark:var(--ntn-check-mark-ink)" );
                    expect( css ).toInclude( "--ntn-check-dash:var(--ntn-check-dash-ink)" );
                } );

                it( "keeps Nocturne's white check art under a white ink", function(){
                    expect( palette.tokensFor( "##7c3aed" ) ).notToInclude( "--ntn-check-mark" );
                } );

                it( "reads at least 4.5:1 on the solid accent", function(){
                    for ( var seed in [ "##7c3aed", "##17a873", "##facc15", "##1d4ed8" ] ) {
                        var css = palette.tokensFor( seed );
                        var fg  = reMatch( "--ntn-accent-fg:##[0-9a-f]{6}", css )[ 1 ].listLast( ":" );
                        var solid = darkStops( css )[ "600" ];
                        expect( palette.contrastRatio( fg, solid ) ).toBeGTE( 4.5, "#seed# fg on 600" );
                    }
                } );

            } );

            describe( "the output", function(){

                it( "contains only generated colour values, never the raw input", function(){
                    var css = palette.tokensFor( "oklch(0.54 0.25 293)" );
                    expect( css ).notToInclude( "oklch(" );
                    expect( css ).notToInclude( "<" );
                    // Every value is a hex, or a pointer at Nocturne's own dark check art.
                    var values = reMatch( ":(##[0-9a-f]{6}|var\(--ntn-check-(mark|dash)-ink\))(;|})", css );
                    var declarations = reMatch( "--ntn-[a-z0-9-]+:", css );
                    expect( arrayLen( values ) ).toBe( arrayLen( declarations ) );
                } );

                it( "computes the same contrast as the WCAG reference points", function(){
                    expect( palette.contrastRatio( "##ffffff", "##000000" ) ).toBeCloseTo( 21, 2 );
                    expect( palette.contrastRatio( "##777777", "##ffffff" ) ).toBeCloseTo( 4.48, 1 );
                } );

            } );

        } );

    }

    /**
     * darkStops
     * The { "100": "#hex", ... } dark-mode stops parsed out of generated CSS.
     *
     * @css The output of tokensFor().
     */
    private struct function darkStops( required string css ) {
        var block = listFirst( arguments.css, "}" );
        return stopsIn( block );
    }

    /**
     * lightStops
     * The light-mode overrides (100-400) parsed out of generated CSS.
     *
     * @css The output of tokensFor().
     */
    private struct function lightStops( required string css ) {
        var block = listGetAt( arguments.css, 2, "}" );
        return stopsIn( block );
    }

    /**
     * stopsIn
     * Accent stop declarations in one CSS block, as { "stop": "#hex" }.
     *
     * @block One rule's text.
     */
    private struct function stopsIn( required string block ) {
        var stops = {};
        for ( var decl in reMatch( "--ntn-accent-[0-9]{3}:##[0-9a-f]{6}", arguments.block ) ) {
            stops[ listGetAt( decl, 3, "-:" ) ] = listLast( decl, ":" );
        }
        return stops;
    }

}
