/**
 * ESLint config: the wp-scripts defaults, plus the rule that points to the
 * recommended design system components.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

const defaultConfig = require( '@wordpress/scripts/config/eslint.config.cjs' );

module.exports = [
	...defaultConfig,
	{
		rules: {
			'@wordpress/use-recommended-components': 'error',
			'@wordpress/i18n-text-domain': [
				'error',
				{ allowedTextDomain: 'my-plugin' },
			],
		},
	},
];
