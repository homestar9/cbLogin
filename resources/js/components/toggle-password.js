'use strict'

class TogglePassword {

    /**
     * constructor
     *
     * Adds a visibility toggle to a password field. The button keeps a fixed
     * aria-label ("Show password") and reports its state through aria-pressed,
     * which is how a toggle button should behave for a screen reader. The two
     * icons inside it (views/shared/_eyeIcons.cfm) swap with the state.
     *
     * @param {string} toggler Selector for the toggle button.
     * @param {string} selector Selector for the password field.
     */
    constructor( toggler, selector ) {

        this.toggleElement = document.querySelector( toggler );
        this.inputElement = document.querySelector( selector );

        if ( !this.toggleElement || !this.inputElement ) {
            return;
        }

        this.toggleElement.addEventListener( 'click', this.handleClick.bind( this ) );

    }

    /**
     * handleClick
     *
     * Shows or hides the password and updates the button to match.
     */
    handleClick() {

        const showing = this.inputElement.type === 'password';

        this.inputElement.type = showing ? 'text' : 'password';
        this.toggleElement.setAttribute( 'aria-pressed', showing ? 'true' : 'false' );

        // SVG elements have no `hidden` property, so toggle the attribute.
        this.toggleElement.querySelectorAll( '[data-login-eye]' ).forEach( ( icon ) => {
            icon.toggleAttribute( 'hidden', icon.getAttribute( 'data-login-eye' ) !== ( showing ? 'hide' : 'show' ) );
        } );
    }

}

export default TogglePassword;
