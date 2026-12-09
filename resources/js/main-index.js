// The /login/ page: the login form and, with dualForm, the reset form beside it.
// panelSwap() swaps between the two (it replaced Bootstrap's Collapse, so the module
// ships no Bootstrap JavaScript at all).
import panelSwap from './components/panelSwap';
import LoginForm from './components/login-form';
import ResetForm from './components/reset-form';
import passkey from './components/passkey';

panelSwap();

// Only initialize forms present on this version of the login page.
if ( document.querySelector( '#login-form' ) ) {
    new LoginForm();
}

if ( document.querySelector( '#reset-form' ) ) {
    new ResetForm();
}

// Passkey sign-in, only when the server rendered the passkey block (views/main/_passkey.cfm).
passkey();
