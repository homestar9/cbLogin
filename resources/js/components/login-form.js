'use strict'

import JustValidate from 'just-validate';
import TogglePassword from './toggle-password';
import { defaults as validatorDefaults, errorsIn, trackFieldStates } from './validatorDefaults';

class LoginForm {

    /**
     * constructor
     *
     * Validates the login form in the browser and wires the password toggle.
     */
    constructor() {

        const form = document.querySelector( '#login-form' );
        const validatorLogin = new JustValidate( form, validatorDefaults );
        const usernameType = document.querySelector( '#username' ).getAttribute( 'data-type' );

        validatorLogin
            .addField( '#username', [
                { rule: 'required' },
                { rule: usernameType }
            ], errorsIn( '#username' ) )
            .addField( '#password', [
                { rule: 'required' }
            ], errorsIn( '#password' ) )
            .onSuccess( () => {
                // Not event.currentTarget: it is null when the submit was started by
                // script (requestSubmit(), password managers). The prototype call also
                // works if a field named "submit" ever shadows form.submit().
                HTMLFormElement.prototype.submit.call( form );
            } );

        trackFieldStates( validatorLogin, form );

        const togglePassword = new TogglePassword( '#togglePassword', '#password' );
    }

}

export default LoginForm;
