/**
 * Route of the settings page. Boot uses `title()` as the document title and
 * announces it to screen readers.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * WordPress dependencies
 */
import { __ } from '@wordpress/i18n';

export const route = {
	title: () => __( 'Item settings', 'my-plugin' ),
};
