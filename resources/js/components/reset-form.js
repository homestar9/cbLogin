'use strict'

import JustValidate from 'just-validate';
import { defaults as validatorDefaults, errorsIn, trackFieldStates } from './validatorDefaults';

class ResetForm {

    /**
     * constructor
     *
     * Validates the password reset request form in the browser.
     */
    constructor() {

        const form = document.querySelector( '#reset-form' );
        const validator = new JustValidate( form, validatorDefaults );

        validator
            .addField( '#resetEmailAddress', [
                { rule: 'required' },
                { rule: 'email' }
            ], errorsIn( '#resetEmailAddress' ) )
            .onSuccess( () => {
                // Not event.currentTarget: it is null when the submit was started by
                // script (requestSubmit(), password managers). The prototype call also
                // works if a field named "submit" ever shadows form.submit().
                HTMLFormElement.prototype.submit.call( form );
            } );

        trackFieldStates( validator, form );
    }

}

export default ResetForm;
