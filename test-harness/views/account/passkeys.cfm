<cfoutput>
<h2>Passkeys for #encodeForHTML( prc.user.getUsername() )#</h2>

<ul data-testid="passkey-list">
    <cfloop array="#prc.passkeys#" index="passkey">
        <li>#encodeForHTML( passkey.name )#</li>
    </cfloop>
</ul>

<button type="button" data-add-passkey data-testid="add-passkey">Add a passkey</button>
<p data-passkey-status data-testid="passkey-status" role="status"></p>

<script type="module" src="/includes/account-passkeys.js"></script>
</cfoutput>
