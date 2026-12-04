/**
 * Webpack config: the wp-scripts build plus the admin pages build.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

const defaultConfig = require( '@wordpress/scripts/config/webpack.config' );
const { withAdminPages } = require( './tools/admin-pages-webpack' );

module.exports = withAdminPages( defaultConfig, {
	source: 'src/admin-pages',
	textDomain: 'my-plugin',
} );
