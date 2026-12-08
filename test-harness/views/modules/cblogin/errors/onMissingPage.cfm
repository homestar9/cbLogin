<!---
    Host-side override of the login module's `errors/onMissingPage` (404) view.
    Used by tests/specs/integration/ViewOverrideTest.cfc to verify that
    `viewParentLookup = true` lets a host app shadow a module view by name.

    ColdBox's viewParentLookup checks the parent app under views/modules/<module>/
    (here: views/modules/cblogin/) BEFORE falling back to the module's own view. The
    login module ships its own errors/onMissingPage.cfm, so an override placed at the
    plain views/errors/onMissingPage.cfm would never win — it must live here. The
    sentinel string below is asserted by that spec.
--->
<cfoutput>
<div data-testid="host-overridden-404">__HOST_OVERRIDE_404__</div>
</cfoutput>
