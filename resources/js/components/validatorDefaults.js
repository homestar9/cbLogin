'use strict'

import { cls } from './prefix';

// Shared JustValidate options for every login form.
//
// The kit draws a field's invalid state from attributes, not classes:
// aria-invalid="true" on the input, or data-invalid on the field block. So
// JustValidate adds no classes of its own to the input, and trackFieldStates()
// below sets both attributes once JustValidate has rendered its messages.
const defaults = {
    errorFieldCssClass: [],
    successFieldCssClass: [],
    errorLabelCssClass: [],
    errorLabelStyle: {},
    focusInvalidField: true
};

/**
 * errorsIn
 *
 * Per-field JustValidate config that renders the field's error message inside its
 * kit `__error` element, which the input's aria-describedby already points at.
 *
 * @param {string} selector The input selector passed to addField().
 * @returns {object} The field config ({} when the markup has no error slot).
 */
function errorsIn( selector ) {
    const input = document.querySelector( selector );
    const block = input ? input.closest( '.' + cls( 'field' ) ) : null;
    const slot  = block ? block.querySelector( '.' + cls( 'field__error' ) ) : null;
    return slot ? { errorsContainer: slot } : {};
}

/**
 * syncFieldStates
 *
 * Mirrors what JustValidate rendered onto the attributes the kit styles. A field
 * counts as invalid only while its error slot holds a message, so a field the user
 * has not touched yet never turns red before the first submit.
 *
 * @param {HTMLFormElement} form The validated form.
 */
function syncFieldStates( form ) {
    form.querySelectorAll( '.' + cls( 'field' ) ).forEach( ( block ) => {
        const slot  = block.querySelector( '.' + cls( 'field__error' ) );
        const input = block.querySelector( 'input' );
        if ( !slot || !input ) {
            return;
        }
        const invalid = slot.querySelector( '.just-validate-error-label' ) !== null;
        slot.hidden = !invalid;
        if ( invalid ) {
            input.setAttribute( 'aria-invalid', 'true' );
            block.setAttribute( 'data-invalid', '' );
        } else {
            input.removeAttribute( 'aria-invalid' );
            block.removeAttribute( 'data-invalid' );
        }
    } );
}

/**
 * trackFieldStates
 *
 * Keeps the kit's invalid state in step with a JustValidate instance. JustValidate
 * calls onValidate after it has rendered or cleared the messages, both on submit and
 * as the user edits a field.
 *
 * @param {object} validator The JustValidate instance.
 * @param {HTMLFormElement} form The form it validates.
 */
function trackFieldStates( validator, form ) {
    validator.onValidate( () => syncFieldStates( form ) );
}

export { defaults, errorsIn, syncFieldStates, trackFieldStates };
