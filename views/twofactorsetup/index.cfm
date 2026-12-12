<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;

// Loaded by handlers/TwoFactorSetup.cfc. Nobody is logged in yet: the user is the
// pending login's, and every value from the provider is plain data, encoded here.
setup       = prc.setup;
enrolmentId = setup.enrolment.enrolmentId;
minutesLeft = max( 1, ceiling( setup.secondsLeft / 60 ) );

startUrl   = event.buildLink( '#prc.entryPoint#.two-factor.setup.start.' );
confirmUrl = event.buildLink( '#prc.entryPoint#.two-factor.setup.confirm.' );
resendUrl  = event.buildLink( '#prc.entryPoint#.two-factor.setup.resend.' );
finishUrl  = event.buildLink( '#prc.entryPoint#.two-factor.finish.' );
logoutUrl  = event.buildLink( '#prc.entryPoint#.logout.' );

// The picker lists recommended methods first, the rest under "Use a different method".
recommended = [];
others      = [];
if ( setup.screen == "pick" ) {
    for ( item in setup.methods ) {
        if ( item.recommended ) {
            recommended.append( item );
        } else {
            others.append( item );
        }
    }
    // With nothing recommended, the first method takes the top spot.
    if ( !recommended.len() && others.len() ) {
        recommended.append( others[ 1 ] );
        others.deleteAt( 1 );
    }
}
</cfscript>
<cfoutput>

    <div class="login-forms" data-testid="setup-page" data-setup-screen="#encodeForHtmlAttribute( setup.screen )#">

        <cfswitch expression="#setup.screen#">

            <!--- The method picker. --->
            <cfcase value="pick">

                <div class="#p#-card__head login-shell__head">
                    <div>
                        <h1 class="#p#-card__title">Set up two-factor login</h1>
                        <p class="#p#-card__sub" data-testid="setup-why">Your account needs a second step at sign-in, so a stolen password alone cannot open it.</p>
                    </div>
                </div>

                #view( view = "shared/messages", module = "cblogin" )#

                <div class="#p#-card__body">

                    <cfif !recommended.len()>
                        <p class="#p#-card__sub" data-testid="setup-no-methods">There is no way to set up two-factor login right now. Please contact support.</p>
                    <cfelse>
                        <form method="post" action="#startUrl#" data-testid="setup-pick-form">
                            <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />

                            <div class="#p#-radio-group">
                                <cfloop array="#recommended#" item="method">
                                    <label class="#p#-radio" data-testid="setup-method">
                                        <input type="radio" name="methodId" value="#encodeForHtmlAttribute( method.id )#" <cfif compare( method.id, recommended[ 1 ].id ) == 0>checked</cfif> />
                                        <span class="#p#-radio__label">#encodeForHtml( method.label )#
                                            <cfif len( method.description )><span class="#p#-radio__desc">#encodeForHtml( method.description )#</span></cfif>
                                        </span>
                                    </label>
                                </cfloop>
                            </div>

                            <cfif others.len()>
                                <div class="#p#-divider-label">Use a different method</div>
                                <div class="#p#-radio-group">
                                    <cfloop array="#others#" item="method">
                                        <label class="#p#-radio" data-testid="setup-method">
                                            <input type="radio" name="methodId" value="#encodeForHtmlAttribute( method.id )#" />
                                            <span class="#p#-radio__label">#encodeForHtml( method.label )#
                                                <cfif len( method.description )><span class="#p#-radio__desc">#encodeForHtml( method.description )#</span></cfif>
                                            </span>
                                        </label>
                                    </cfloop>
                                </div>
                            </cfif>

                            <div class="login-buttons">
                                <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block" data-testid="setup-pick">Continue</button>
                            </div>
                        </form>
                    </cfif>

                </div>

            </cfcase>

            <!--- A phone number, for a method that sends codes to one. --->
            <cfcase value="destination">

                <div class="#p#-card__head login-shell__head">
                    <div>
                        <h1 class="#p#-card__title">#encodeForHtml( setup.method.label )#</h1>
                        <p class="#p#-card__sub">Enter the phone number to send your codes to, with its country code.</p>
                    </div>
                </div>

                #view( view = "shared/messages", module = "cblogin" )#

                <div class="#p#-card__body">
                    <form method="post" action="#startUrl#" data-testid="setup-destination-form">
                        <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />
                        <input type="hidden" name="methodId" value="#encodeForHtmlAttribute( setup.method.id )#" />

                        <div class="#p#-field">
                            <label class="#p#-field__label" for="setupDestination">Phone number</label>
                            <span class="#p#-field__control">
                                <input type="tel"
                                    id="setupDestination"
                                    name="destination"
                                    value="#encodeForHtmlAttribute( setup.destination )#"
                                    placeholder=" "
                                    maxlength="64"
                                    autocomplete="tel"
                                    required
                                    autofocus
                                />
                            </span>
                        </div>

                        <div class="login-buttons">
                            <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block" data-testid="setup-send">Send a code</button>
                        </div>
                    </form>

                    <!--- A POST to start with no method forgets the held step, so the picker shows again. --->
                    <form method="post" action="#startUrl#" data-testid="setup-different-form">
                        <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />
                        <div class="login-buttons">
                            <button type="submit" class="#p#-btn #p#-btn--subtle #p#-btn--block" data-testid="setup-different">Use a different method</button>
                        </div>
                    </form>
                </div>

            </cfcase>

            <!--- Scan a QR code, or enter a code that was sent. --->
            <cfcase value="step">

                <cfset step = setup.step>

                <div class="#p#-card__head login-shell__head">
                    <div>
                        <h1 class="#p#-card__title" data-testid="setup-step-title">#encodeForHtml( step.title )#</h1>
                        <p class="#p#-card__sub" data-testid="setup-step-prompt">#encodeForHtml( step.prompt )#</p>
                    </div>
                </div>

                #view( view = "shared/messages", module = "cblogin" )#

                <div class="#p#-card__body">

                    <cfif step.kind == "scan">
                        <!--- components/setupPage.js draws the QR code in the browser from this
                              URI with a bundled library: the secret never leaves the page. --->
                        <div class="login-setup-qr"
                            data-login-qr="#encodeForHtmlAttribute( step.otpAuthUri )#"
                            role="img"
                            aria-label="QR code for your authenticator app"
                            data-testid="setup-qr"
                        ></div>
                        <p class="#p#-card__sub">Can't scan it? Enter this key in your app instead:</p>
                        <p class="login-setup-key" data-testid="setup-secret">#encodeForHtml( step.secret )#</p>
                    <cfelseif len( step.destination )>
                        <p class="#p#-card__sub" data-testid="setup-destination">
                            <cfif step.sent>We sent a code to<cfelse>Codes go to</cfif> #encodeForHtml( step.destination )#.
                        </p>
                    </cfif>

                    <form method="post" action="#confirmUrl#" data-testid="setup-confirm-form" novalidate>
                        <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />

                        <div class="#p#-field">
                            <label class="#p#-field__label" for="setupCode">Verification code</label>
                            <span class="#p#-field__control">
                                <input type="text"
                                    id="setupCode"
                                    name="code"
                                    value=""
                                    placeholder=" "
                                    maxlength="64"
                                    autocomplete="one-time-code"
                                    autocapitalize="off"
                                    spellcheck="false"
                                    <cfif step.numeric>inputmode="numeric"</cfif>
                                    autofocus
                                />
                            </span>
                        </div>

                        <div class="login-buttons">
                            <!--- First submit button in the form, so pressing Enter confirms. --->
                            <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block" data-testid="setup-confirm">Verify</button>
                            <cfif step.canResend>
                                <button type="submit"
                                    formaction="#resendUrl#"
                                    formnovalidate
                                    class="#p#-btn #p#-btn--subtle #p#-btn--block"
                                    data-testid="setup-resend"
                                >Send a new code</button>
                            </cfif>
                        </div>
                    </form>

                    <!--- A POST to start with no method forgets the held step, so the picker shows again. --->
                    <form method="post" action="#startUrl#" data-testid="setup-different-form">
                        <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />
                        <div class="login-buttons">
                            <button type="submit" class="#p#-btn #p#-btn--subtle #p#-btn--block" data-testid="setup-different">Use a different method</button>
                        </div>
                    </form>

                </div>

            </cfcase>

            <!--- The recovery codes, straight from the confirm response: never stored, shown once. --->
            <cfcase value="codes">

                <div class="#p#-card__head login-shell__head">
                    <div>
                        <h1 class="#p#-card__title">Save your recovery codes</h1>
                        <p class="#p#-card__sub">Each code signs you in once if you lose your device. Keep them somewhere safe: they will not be shown again.</p>
                    </div>
                </div>

                #view( view = "shared/messages", module = "cblogin" )#

                <div class="#p#-card__body" data-login-recovery>

                    <ol class="login-setup-codes" data-login-recovery-codes data-testid="setup-recovery-codes">
                        <cfloop array="#setup.recoveryCodes#" item="recoveryCode">
                            <li>#encodeForHtml( recoveryCode )#</li>
                        </cfloop>
                    </ol>

                    <!--- Revealed by components/setupPage.js: without JavaScript they would do nothing. --->
                    <div class="login-setup-actions" data-login-recovery-actions hidden>
                        <button type="button" class="#p#-btn #p#-btn--block" data-login-recovery-copy data-testid="setup-copy">Copy</button>
                        <button type="button" class="#p#-btn #p#-btn--block" data-login-recovery-download data-testid="setup-download">Download</button>
                    </div>

                    <form method="post" action="#finishUrl#" data-testid="setup-finish-form">
                        <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />

                        <label class="#p#-check login-setup-saved">
                            <input type="checkbox" name="saved" value="1" required data-testid="setup-saved" />
                            <span class="#p#-check__label">I have saved these codes</span>
                        </label>

                        <div class="login-buttons">
                            <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block" data-testid="setup-continue">Continue</button>
                        </div>
                    </form>

                </div>

            </cfcase>

            <!--- Set-up is done (for example after a reload of the recovery codes). --->
            <cfdefaultcase>

                <div class="#p#-card__head login-shell__head">
                    <div>
                        <h1 class="#p#-card__title">Two-factor login is set up</h1>
                        <p class="#p#-card__sub">You will be asked for a code each time you sign in.</p>
                    </div>
                </div>

                #view( view = "shared/messages", module = "cblogin" )#

                <div class="#p#-card__body">
                    <form method="post" action="#finishUrl#" data-testid="setup-finish-form">
                        <input type="hidden" name="enrolmentId" value="#encodeForHtmlAttribute( enrolmentId )#" />
                        <div class="login-buttons">
                            <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block" data-testid="setup-continue">Continue</button>
                        </div>
                    </form>
                </div>

            </cfdefaultcase>

        </cfswitch>

        <!--- On every screen: when the sign-in expires, and a way out. Logout is POST-only
              and also ends a login that is still being set up. --->
        <div class="#p#-card__body login-setup-footer">
            <p class="#p#-card__sub" data-testid="setup-expiry">This sign-in expires in about #minutesLeft# minute<cfif minutesLeft != 1>s</cfif>.</p>
            <form method="post" action="#logoutUrl#" data-testid="setup-logout-form">
                <button type="submit" class="#p#-btn #p#-btn--subtle #p#-btn--block" data-testid="setup-logout">Use a different account</button>
            </form>
        </div>

    </div>

</cfoutput>
