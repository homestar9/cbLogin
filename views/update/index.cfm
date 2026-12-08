<cfscript>
// Kit blocks take the active class prefix; always write them #p#-name.
p = prc.theme.prefix;
</cfscript>
<cfoutput>

    <form
        id="update-form"
        method="post"
        autocomplete="off"
        novalidate
    >

        <div class="#p#-card__head login-shell__head">
            <h1 class="#p#-card__title">#prc.settings.update.header#</h1>
        </div>

        #view(
            view = "shared/messages",
            module = "cblogin"
        )#

        <div class="#p#-card__body">

            <div class="#p#-stack">

                <div class="#p#-field">
                    <label class="#p#-field__label" for="newPassword">#prc.settings.password.label#</label>
                    <span class="#p#-field__control">
                        <input
                            type="password"
                            id="newPassword"
                            name="newPassword"
                            placeholder="Create a password"
                            value=""
                            autocomplete="new-password"
                            data-minlength="#prc.passwordSettings.minLength#"
                            data-maxlength="#prc.passwordSettings.maxLength#"
                            aria-describedby="newPassword-hint newPassword-error"
                        />
                        <button type="button"
                            class="#p#-field__action"
                            id="toggleNewPassword"
                            aria-label="Show password"
                            aria-pressed="false"
                            aria-controls="newPassword"
                        >
                            #view( view = "shared/_eyeIcons", module = "cblogin" )#
                        </button>
                    </span>

                    <!--- Strength meter (update-index.js). The tone modifier and the fill
                          width are set from JavaScript; the server renders it empty. --->
                    <div class="#p#-progress #p#-progress--sm" id="password-strength-progress">
                        <div class="#p#-progress__head">
                            <span class="#p#-progress__label">Strength</span>
                            <span class="#p#-progress__value" id="password-strength" aria-hidden="true"></span>
                        </div>
                        <div class="#p#-progress__track"
                            role="progressbar"
                            aria-label="Password strength"
                            aria-valuenow="0"
                            aria-valuemin="0"
                            aria-valuemax="100"
                            aria-valuetext="No password yet"
                        >
                            <div class="#p#-progress__fill"></div>
                        </div>
                    </div>

                    <div class="#p#-field__hint" id="newPassword-hint">At least #prc.passwordSettings.minLength# characters.</div>
                    <div class="#p#-field__error" id="newPassword-error" hidden></div>
                </div>

                <div class="#p#-field">
                    <label class="#p#-field__label" for="newPasswordConfirm">Confirm Password</label>
                    <span class="#p#-field__control">
                        <input
                            type="password"
                            id="newPasswordConfirm"
                            name="newPasswordConfirm"
                            placeholder="Confirm your password"
                            value=""
                            autocomplete="new-password"
                            aria-describedby="password-confirm-message newPasswordConfirm-error"
                        />
                        <button type="button"
                            class="#p#-field__action"
                            id="toggleNewPasswordConfirm"
                            aria-label="Show password"
                            aria-pressed="false"
                            aria-controls="newPasswordConfirm"
                        >
                            #view( view = "shared/_eyeIcons", module = "cblogin" )#
                        </button>
                    </span>
                    <!--- "Match" once both fields agree (update-index.js). --->
                    <div class="#p#-field__hint" id="password-confirm-message" aria-live="polite"></div>
                    <div class="#p#-field__error" id="newPasswordConfirm-error" hidden></div>
                </div>

            </div>

            <div class="login-buttons">

                <button type="submit" class="#p#-btn #p#-btn--primary #p#-btn--block">
                    Save New Password
                </button>

                <a href="#event.buildLink( '#prc.entryPoint#.' )#" class="#p#-btn #p#-btn--subtle #p#-btn--block">Cancel</a>

            </div>

        </div>

    </form>

</cfoutput>
