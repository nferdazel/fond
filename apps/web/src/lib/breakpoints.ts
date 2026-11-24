/**
 * The one breakpoint the JavaScript and the CSS both depend on.
 *
 * The invoice form moves between the desktop panel and the dialog based on
 * `matchMedia(DESKTOP_PANEL)`, and the panel is hidden by a CSS media query at
 * the same width. Two literals drifted apart once already, so the query lives
 * here and both sides import it.
 */
export const DESKTOP_PANEL = '(min-width: 1421px)';
