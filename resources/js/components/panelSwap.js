'use strict'

/**
 * panelSwap
 *
 * Swaps between the login and reset panels on the /login/ page (views/main/index.cfm
 * with dualForm) without a page load. It replaced Bootstrap's Collapse.
 *
 * Each control is a real link to the other page, carrying
 * data-login-swap="<panel id>". Without JavaScript the link simply navigates. With
 * it, a click shows that panel, hides the others with the `hidden` attribute, keeps
 * aria-expanded in step on every control, and moves focus to the first field of the
 * panel that appeared so keyboard and screen-reader users land in the new form.
 */
function panelSwap() {

    const controls = document.querySelectorAll( '[data-login-swap]' );
    const panels = document.querySelectorAll( '[data-login-panel]' );

    controls.forEach( ( control ) => {
        control.addEventListener( 'click', ( event ) => {

            const target = document.getElementById( control.getAttribute( 'data-login-swap' ) );
            if ( !target ) {
                return; // no panel on this page: let the link navigate
            }
            event.preventDefault();

            panels.forEach( ( panel ) => {
                panel.hidden = panel !== target;
            } );
            controls.forEach( ( other ) => {
                const shown = other.getAttribute( 'data-login-swap' ) === target.id;
                other.setAttribute( 'aria-expanded', shown ? 'true' : 'false' );
            } );

            const first = target.querySelector( 'input:not([type="hidden"]):not([disabled])' );
            if ( first ) {
                first.focus();
            }

        } );
    } );

}

export default panelSwap;
