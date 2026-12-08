// The password update page: validation, the two show/hide toggles, the strength
// meter (a kit progress block) and the "Match" hint under the confirm field.
import JustValidate from 'just-validate';
import TogglePassword from './components/toggle-password';
import { cls } from './components/prefix';
import { defaults as validatorDefaults, errorsIn, trackFieldStates } from './components/validatorDefaults';

// Start loading zxcvbn without blocking page setup. The keyup handler waits for it.
let zxcvbnFn = null;
const loadZxcvbn = import( 'zxcvbn' ).then( ( m ) => ( zxcvbnFn = m.default ) );

const newPasswordElem = document.getElementById( 'newPassword' );
const newPasswordConfirmElem = document.getElementById( 'newPasswordConfirm' );

const toggleNewPassword = new TogglePassword( '#toggleNewPassword', '#newPassword' );
const toggleNewPasswordConfirm = new TogglePassword( '#toggleNewPasswordConfirm', '#newPasswordConfirm' );

const form = document.querySelector( '#update-form' );
const validator = new JustValidate( form, validatorDefaults );

// The strength meter. Its tone is one kit modifier on the progress block. Each class
// is written out in full through cls() so the PurgeCSS build keeps its CSS.
const TONES = {
    weak: cls( 'progress--danger' ),
    fair: cls( 'progress--warning' ),
    strong: cls( 'progress--success' )
};
const progress = document.getElementById( 'password-strength-progress' );
const track = progress.querySelector( '[role="progressbar"]' );
const fill = progress.querySelector( '.' + cls( 'progress__fill' ) );
const strengthLabel = document.getElementById( 'password-strength' );
const confirmMessage = document.getElementById( 'password-confirm-message' );

const minLength = parseInt( newPasswordElem.getAttribute( 'data-minlength' ) );
const maxlength = parseInt( newPasswordElem.getAttribute( 'data-maxlength' ) );

validator
    .addField( '#newPassword', [
        { rule: 'required' },
        {
            validator: ( value, fields ) => {
                return (
                    value.length >= minLength &&
                    value.length <= maxlength
                );
            },
            errorMessage: `Password must be between ${ minLength } and ${ maxlength } characters`
        }
    ], errorsIn( '#newPassword' ) )
    .addField( '#newPasswordConfirm', [
        { rule: 'required' },
        {
            validator: ( value, fields ) => {
                if (
                    fields[ '#newPassword' ] &&
                    fields[ '#newPassword' ].elem
                ) {
                    return value === fields[ '#newPassword' ].elem.value;
                }

                return true;
            },
            errorMessage: 'Passwords should be the same'
        }
    ], errorsIn( '#newPasswordConfirm' ) )
    .onSuccess( () => {
        // Not event.currentTarget: it is null when the submit was started by
        // script (requestSubmit(), password managers). The prototype call also
        // works if a field named "submit" ever shadows form.submit().
        HTMLFormElement.prototype.submit.call( form );
    } );

trackFieldStates( validator, form );

/**
 * strengthOf
 *
 * Turns a zxcvbn score into the meter's percentage, word and tone.
 *
 * @param {string} password The current password.
 * @param {number} score The zxcvbn score, 0 to 4.
 * @returns {{ percent: number, label: string, tone: string }} The meter state.
 */
function strengthOf( password, score ) {
    if ( !password ) {
        return { percent: 0, label: '', tone: '' };
    }
    const percent = Math.round( ( score ? score : 1 ) * 25 );
    if ( percent < 50 ) {
        return { percent, label: percent < 25 ? 'Terrible' : 'Weak', tone: 'weak' };
    }
    if ( percent < 75 ) {
        return { percent, label: 'Medium', tone: 'fair' };
    }
    return { percent, label: percent < 100 ? 'Strong' : 'Excellent', tone: 'strong' };
}

const passwordChangeHandler = async function( event ) {

    const password = this.value;          // Capture this keyup value before waiting.
    if ( !zxcvbnFn ) { await loadZxcvbn; }

    const state = strengthOf( password, zxcvbnFn( password ).score );

    Object.values( TONES ).forEach( ( tone ) => progress.classList.remove( tone ) );
    if ( state.tone ) {
        progress.classList.add( TONES[ state.tone ] );
    }

    // The kit sizes the fill from a custom property its own script sets; the module
    // ships no kit script, so set the width directly. CSSOM writes are allowed under
    // a strict style-src, unlike a style="" attribute.
    fill.style.width = state.percent + '%';
    track.setAttribute( 'aria-valuenow', state.percent );
    track.setAttribute( 'aria-valuetext', state.label || 'No password yet' );
    strengthLabel.textContent = state.label;

    passwordConfirmHandler( event );

};

const passwordConfirmHandler = function( event ) {
    const match = newPasswordConfirmElem.value !== '' && newPasswordConfirmElem.value === newPasswordElem.value;
    confirmMessage.textContent = match ? 'Match' : '';
};

// Update the strength and confirmation messages as the user types.
newPasswordElem.addEventListener( 'keyup', passwordChangeHandler );
newPasswordConfirmElem.addEventListener( 'keyup', passwordConfirmHandler );
