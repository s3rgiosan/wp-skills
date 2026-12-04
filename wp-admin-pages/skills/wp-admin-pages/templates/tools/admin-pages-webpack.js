/**
 * Webpack add-on that builds wp-admin pages booted by `@wordpress/boot`.
 *
 * Each folder in the pages source directory that holds a `page.json` is one
 * page. The folder's `route.js` and `content.js` become two script modules.
 * Their imports resolve by the imported package's own `package.json`:
 *
 * - `wpScriptModuleExports`: stays an ES import of a WordPress script module.
 * - `wpScript: true`: reads the `window.wp.*` global of the classic script.
 * - neither: bundled.
 *
 * Every entry gets an `<entry>.asset.php` sidecar with the classic script
 * handles (`dependencies`), the script module IDs (`module_dependencies`) and
 * a `version` hashed from the entry's JS and CSS. The add-on also writes
 * `pages.php`, the page settings from every `page.json`, and `loader.js`, the
 * empty module that each page's dependency graph hangs from.
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the Free
 * Software Foundation; either version 2 of the License, or (at your option)
 * any later version.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

'use strict';

const fs = require( 'fs' );
const path = require( 'path' );
const { createHash } = require( 'crypto' );

const PLUGIN_NAME = 'AdminPagesPlugin';

const WP_NAMESPACE = '@wordpress/';

// Vendor scripts that WordPress registers under these handles and globals.
const VENDOR_SCRIPTS = {
	react: { handle: 'react', global: [ 'React' ] },
	'react-dom': { handle: 'react-dom', global: [ 'ReactDOM' ] },
	'react-dom/client': { handle: 'react-dom', global: [ 'ReactDOM' ] },
	'react/jsx-runtime': {
		handle: 'react-jsx-runtime',
		global: [ 'ReactJSXRuntime' ],
	},
	'react/jsx-dev-runtime': {
		handle: 'react-jsx-runtime',
		global: [ 'ReactJSXRuntime' ],
	},
};

// Plugins from the wp-scripts config that the page build keeps. The build
// drops the dependency extraction, block.json copy, PHP paths, blocks manifest
// and fast refresh plugins, which serve classic scripts and blocks.
const KEPT_PLUGINS = [
	'DefinePlugin',
	'MiniCssExtractPlugin',
	'RtlCssPlugin',
	'BundleAnalyzerPlugin',
];

const PAGE_KEYS = {
	title: 'string',
	menuTitle: 'string',
	submenuTitle: 'string',
	capability: 'string',
	parent: 'string',
	icon: 'string',
	position: 'number',
	dataGlobal: 'string',
	preload: 'array',
};

// Methods that WordPress can preload.
const PRELOAD_METHODS = [ 'GET', 'OPTIONS' ];

// Page folder names become menu slugs, script module IDs and element IDs.
const PAGE_SLUG_PATTERN = /^[a-z0-9-]+$/;

const TRANSLATED_KEYS = [ 'title', 'menuTitle', 'submenuTitle' ];

/**
 * Converts `core-data` to `coreData`.
 *
 * @param {string} name Package name without the scope.
 * @return {string} The name in camelCase.
 */
function camelCaseDash( name ) {
	return name.replace( /-([a-z])/g, ( _, letter ) => letter.toUpperCase() );
}

/**
 * Finds and reads a package's `package.json` from the importing file's folder
 * upward, the same way Node resolves `node_modules`.
 *
 * @param {string} packageName Package name, such as `@wordpress/data`.
 * @param {string} fromDir     Folder of the importing file.
 * @return {Object|null} The parsed `package.json`, or null when not installed.
 */
function readPackageJson( packageName, fromDir ) {
	let dir = fromDir;
	while ( true ) {
		const file = path.join(
			dir,
			'node_modules',
			packageName,
			'package.json'
		);
		if ( fs.existsSync( file ) ) {
			return JSON.parse( fs.readFileSync( file, 'utf8' ) );
		}
		const parent = path.dirname( dir );
		if ( parent === dir ) {
			return null;
		}
		dir = parent;
	}
}

/**
 * Decides how an import resolves at runtime.
 *
 * @param {string} request Import specifier.
 * @param {string} fromDir Folder of the importing file.
 * @return {Object|null} `{ kind: 'script', handle, global }`,
 *                       `{ kind: 'module', id }`, or null to bundle.
 */
function classifyRequest( request, fromDir ) {
	if ( VENDOR_SCRIPTS[ request ] ) {
		return { kind: 'script', ...VENDOR_SCRIPTS[ request ] };
	}

	if ( ! request.startsWith( WP_NAMESPACE ) ) {
		return null;
	}

	const [ name, ...rest ] = request.slice( WP_NAMESPACE.length ).split( '/' );
	const packageName = WP_NAMESPACE + name;
	const subpath = rest.length ? './' + rest.join( '/' ) : '.';
	const pkg = readPackageJson( packageName, fromDir );

	if ( ! pkg ) {
		throw new Error(
			`${ PLUGIN_NAME }: "${ request }" is imported from ${ fromDir }, but ${ packageName } is not installed. Install every @wordpress/* package that the pages import, so the build can read how it loads.`
		);
	}

	if ( pkg.wpScriptModuleExports ) {
		const moduleExports =
			typeof pkg.wpScriptModuleExports === 'string'
				? { '.': pkg.wpScriptModuleExports }
				: pkg.wpScriptModuleExports;
		if ( Object.prototype.hasOwnProperty.call( moduleExports, subpath ) ) {
			return { kind: 'module', id: request };
		}
	}

	if ( pkg.wpScript === true && subpath === '.' ) {
		return {
			kind: 'script',
			handle: 'wp-' + name,
			global: [ 'wp', camelCaseDash( name ) ],
		};
	}

	return null;
}

/**
 * Formats a value as PHP source.
 *
 * @param {string|number|boolean|Array|Object} value  Value to format.
 * @param {string}                             indent Current indentation.
 * @return {string} PHP source.
 */
function toPhp( value, indent = '' ) {
	if ( typeof value === 'string' ) {
		return (
			"'" + value.replace( /\\/g, '\\\\' ).replace( /'/g, "\\'" ) + "'"
		);
	}
	if ( typeof value === 'number' || typeof value === 'boolean' ) {
		return JSON.stringify( value );
	}
	if ( value && value.__php ) {
		return value.__php;
	}
	const inner = indent + '\t';
	const entries = Array.isArray( value )
		? value.map( ( item ) => inner + toPhp( item, inner ) )
		: Object.entries( value ).map(
				( [ key, item ] ) =>
					inner + toPhp( key ) + ' => ' + toPhp( item, inner )
			);
	if ( ! entries.length ) {
		return 'array()';
	}
	return 'array(\n' + entries.join( ',\n' ) + ',\n' + indent + ')';
}

/**
 * Reads and checks one page's `page.json`.
 *
 * @param {string} file Path to `page.json`.
 * @return {Object} The page settings.
 */
function readPageJson( file ) {
	let page;
	try {
		page = JSON.parse( fs.readFileSync( file, 'utf8' ) );
	} catch ( error ) {
		throw new Error( `${ PLUGIN_NAME }: ${ file }: ${ error.message }` );
	}

	if ( typeof page.title !== 'string' || ! page.title ) {
		throw new Error( `${ PLUGIN_NAME }: ${ file }: "title" is required.` );
	}

	for ( const [ key, value ] of Object.entries( page ) ) {
		if ( key === '$schema' ) {
			continue;
		}
		const type = PAGE_KEYS[ key ];
		if ( ! type ) {
			throw new Error(
				`${ PLUGIN_NAME }: ${ file }: unknown key "${ key }". Known keys: ${ Object.keys(
					PAGE_KEYS
				).join( ', ' ) }.`
			);
		}
		const valid =
			type === 'array' ? Array.isArray( value ) : typeof value === type;
		if ( ! valid ) {
			throw new Error(
				`${ PLUGIN_NAME }: ${ file }: "${ key }" must be a ${ type }.`
			);
		}
	}

	for ( const entry of page.preload || [] ) {
		const [ route, method ] = Array.isArray( entry ) ? entry : [ entry ];
		const hasValidShape =
			typeof entry === 'string' ||
			( Array.isArray( entry ) &&
				entry.length === 2 &&
				typeof route === 'string' );
		if (
			! hasValidShape ||
			( method !== undefined && ! PRELOAD_METHODS.includes( method ) )
		) {
			throw new Error(
				`${ PLUGIN_NAME }: ${ file }: each "preload" entry must be a path string, or [ path, method ] with the method ${ PRELOAD_METHODS.join(
					' or '
				) }.`
			);
		}
	}

	if (
		page.dataGlobal !== undefined &&
		! /^[A-Za-z_$][A-Za-z0-9_$]*$/.test( page.dataGlobal )
	) {
		throw new Error(
			`${ PLUGIN_NAME }: ${ file }: "dataGlobal" must be a JavaScript identifier.`
		);
	}

	return page;
}

/**
 * Lists the page folders: folders of `source` that hold a `page.json`.
 *
 * @param {string} source Absolute path to the pages source folder.
 * @return {string[]} Page slugs (folder names), sorted.
 */
function findPages( source ) {
	if ( ! fs.existsSync( source ) ) {
		return [];
	}
	const slugs = fs
		.readdirSync( source, { withFileTypes: true } )
		.filter(
			( entry ) =>
				entry.isDirectory() &&
				fs.existsSync( path.join( source, entry.name, 'page.json' ) )
		)
		.map( ( entry ) => entry.name )
		.sort();

	for ( const slug of slugs ) {
		if ( ! PAGE_SLUG_PATTERN.test( slug ) ) {
			throw new Error(
				`${ PLUGIN_NAME }: the page folder "${ slug }" in ${ source } must use only lowercase letters, numbers and hyphens (${ PAGE_SLUG_PATTERN }).`
			);
		}
	}

	return slugs;
}

/**
 * Finds `<dir>/<name>.{js,jsx,ts,tsx}`.
 *
 * @param {string} dir  Folder.
 * @param {string} name File name without extension.
 * @return {string|null} Absolute path, or null.
 */
function findScript( dir, name ) {
	for ( const extension of [ '.js', '.jsx', '.ts', '.tsx' ] ) {
		const file = path.join( dir, name + extension );
		if ( fs.existsSync( file ) ) {
			return file;
		}
	}
	return null;
}

class AdminPagesPlugin {
	/**
	 * @param {Object} options
	 * @param {string} options.source     Absolute path to the pages source folder.
	 * @param {string} options.textDomain Text domain for the menu strings in `pages.php`.
	 */
	constructor( options ) {
		this.options = options;
	}

	/**
	 * Webpack `externals` function.
	 *
	 * @param {Object}                                                                data         Request data.
	 * @param {string}                                                                data.request Import specifier.
	 * @param {string}                                                                data.context Folder of the importing file.
	 * @param {(error?: Error|null, result?: string|string[], type?: string) => void} callback     Webpack callback.
	 */
	externalize( { request, context }, callback ) {
		let match;
		try {
			match = classifyRequest( request, context );
		} catch ( error ) {
			callback( error );
			return;
		}

		if ( ! match ) {
			callback();
			return;
		}

		if ( match.kind === 'module' ) {
			callback( null, request, 'module' );
		} else {
			callback( null, match.global, 'window' );
		}
	}

	apply( compiler ) {
		const { webpack } = compiler;
		const { RawSource } = webpack.sources;

		compiler.hooks.thisCompilation.tap( PLUGIN_NAME, ( compilation ) => {
			// Rebuild when a page.json changes, or a page folder is added.
			compilation.contextDependencies.add( this.options.source );
			for ( const slug of findPages( this.options.source ) ) {
				compilation.fileDependencies.add(
					path.join( this.options.source, slug, 'page.json' )
				);
			}

			compilation.hooks.processAssets.tap(
				{
					name: PLUGIN_NAME,
					stage: webpack.Compilation.PROCESS_ASSETS_STAGE_ANALYSE,
				},
				() => {
					for ( const entrypoint of compilation.entrypoints.values() ) {
						this.emitAssetFile(
							compilation,
							entrypoint,
							RawSource
						);
					}
					this.emitPagesFile( compilation, RawSource );
					compilation.emitAsset(
						'loader.js',
						new RawSource(
							"// Empty module. Each page's dependency graph hangs from it.\n"
						)
					);
				}
			);
		} );
	}

	emitAssetFile( compilation, entrypoint, RawSource ) {
		const classified = new Map();
		const scripts = new Set();
		const modules = new Set();
		const files = new Set();

		for ( const chunk of entrypoint.chunks ) {
			for ( const file of chunk.files ) {
				files.add( file );
			}
			for ( const module of compilation.chunkGraph.getChunkModulesIterable(
				chunk
			) ) {
				for ( const inner of module.modules || [ module ] ) {
					if ( ! inner.externalType ) {
						continue;
					}
					// Classify here, so a module that webpack restored from its
					// cache still lists its dependencies.
					if ( ! classified.has( inner.userRequest ) ) {
						classified.set(
							inner.userRequest,
							classifyRequest(
								inner.userRequest,
								compilation.compiler.context
							)
						);
					}
					const match = classified.get( inner.userRequest );
					if ( ! match ) {
						continue;
					}
					if ( match.kind === 'module' ) {
						modules.add( match.id );
					} else {
						scripts.add( match.handle );
					}
				}
			}
		}

		const jsFile = [ ...files ].find( ( file ) => file.endsWith( '.js' ) );
		if ( ! jsFile ) {
			return;
		}

		// Hash the JS and the CSS, so a style-only change gets a new version.
		const hash = createHash( 'sha256' );
		for ( const file of [ ...files ].sort() ) {
			if ( /\.(js|css)$/.test( file ) ) {
				hash.update( compilation.getAsset( file ).source.buffer() );
			}
		}

		const asset = {
			dependencies: [ ...scripts ].sort(),
			module_dependencies: [ ...modules ]
				.sort()
				.map( ( id ) => ( { id, import: 'static' } ) ),
			version: hash.digest( 'hex' ).slice( 0, 20 ),
		};

		compilation.emitAsset(
			jsFile.replace( /\.js$/, '.asset.php' ),
			new RawSource( `<?php return ${ toPhp( asset ) };\n` )
		);
	}

	emitPagesFile( compilation, RawSource ) {
		const { source, textDomain } = this.options;
		const pages = {};

		for ( const slug of findPages( source ) ) {
			const page = readPageJson( path.join( source, slug, 'page.json' ) );
			const entry = {};
			for ( const [ key, value ] of Object.entries( page ) ) {
				if ( key === '$schema' ) {
					continue;
				}
				// Menu strings go through __() so `wp i18n make-pot` extracts them.
				entry[ key ] = TRANSLATED_KEYS.includes( key )
					? {
							__php: `__( ${ toPhp( value ) }, ${ toPhp(
								textDomain
							) } )`,
						}
					: value;
			}
			pages[ slug ] = entry;
		}

		compilation.emitAsset(
			'pages.php',
			new RawSource(
				'<?php\n' +
					'/**\n' +
					' * Admin page settings, generated from each page.json. Do not edit.\n' +
					' *\n' +
					' * @package ' +
					textDomain +
					'\n' +
					' */\n\n' +
					"defined( 'ABSPATH' ) || exit;\n\n" +
					`return ${ toPhp( pages ) };\n`
			)
		);
	}
}

/**
 * Builds the webpack config for the admin pages from a wp-scripts config.
 *
 * @param {Object} baseConfig         The wp-scripts classic-script config.
 * @param {Object} options
 * @param {string} options.source     Pages source folder.
 * @param {string} options.output     Pages output folder.
 * @param {string} options.textDomain Text domain for the menu strings.
 * @return {Object} Webpack config.
 */
function createPagesConfig( baseConfig, { source, output, textDomain } ) {
	const entry = {};
	for ( const slug of findPages( source ) ) {
		const dir = path.join( source, slug );
		for ( const name of [ 'route', 'content' ] ) {
			const file = findScript( dir, name );
			if ( ! file ) {
				throw new Error(
					`${ PLUGIN_NAME }: ${ dir } needs a ${ name }.js file.`
				);
			}
			entry[ `${ slug }/${ name }` ] = file;
		}
	}

	const plugin = new AdminPagesPlugin( { source, textDomain } );

	const rules = baseConfig.module.rules.map( ( rule ) =>
		addTokenFallbacks( rule )
	);

	return {
		...baseConfig,
		name: 'admin-pages',
		entry,
		devServer: undefined,
		experiments: {
			...baseConfig.experiments,
			outputModule: true,
		},
		output: {
			...baseConfig.output,
			path: output,
			filename: '[name].js',
			chunkFilename: '[name].js',
			module: true,
			chunkFormat: 'module',
			environment: {
				...( baseConfig.output && baseConfig.output.environment ),
				module: true,
			},
			library: { type: 'module' },
			clean: true,
		},
		externals: [ plugin.externalize.bind( plugin ) ],
		module: {
			...baseConfig.module,
			parser: {
				...( baseConfig.module && baseConfig.module.parser ),
				javascript: {
					...( baseConfig.module &&
						baseConfig.module.parser &&
						baseConfig.module.parser.javascript ),
					// One file per entry: dynamic imports join the entry chunk.
					dynamicImportMode: 'eager',
				},
			},
			rules: [
				...rules,
				// Packages such as @wordpress/dataviews declare
				// "sideEffects": false, which drops their CSS imports.
				{ test: /\.(sc|sa|c)ss$/, sideEffects: true },
			],
		},
		optimization: {
			...baseConfig.optimization,
			// Keep each entry's CSS in its own `<entry>.css`.
			splitChunks: false,
			runtimeChunk: false,
		},
		plugins: [
			...( baseConfig.plugins || [] ).filter(
				( item ) =>
					item && KEPT_PLUGINS.includes( item.constructor.name )
			),
			plugin,
		],
	};
}

let tokenFallbacks;

/**
 * Loads the design-token fallback PostCSS plugin when it is installed.
 *
 * @return {Object|null} The PostCSS plugin, or null.
 */
function loadTokenFallbacks() {
	if ( tokenFallbacks === undefined ) {
		try {
			// ESM-only package: needs a Node.js version with require(esm).
			const mod = require(
				require.resolve(
					'@wordpress/theme-build-tools/postcss-plugins/postcss-ds-token-fallbacks',
					{ paths: [ process.cwd() ] }
				)
			);
			tokenFallbacks = mod.default || mod;
		} catch {
			tokenFallbacks = null;
		}
	}
	return tokenFallbacks;
}

/**
 * Adds the design-token fallback plugin to a rule's postcss-loader, when the
 * rule carries wp-scripts' built-in PostCSS plugin list. A project with its own
 * PostCSS config adds the plugin there.
 *
 * @param {Object} rule Webpack rule.
 * @return {Object} The rule, copied when changed.
 */
function addTokenFallbacks( rule ) {
	if ( ! Array.isArray( rule.use ) ) {
		return rule;
	}
	const fallbacks = loadTokenFallbacks();
	if ( ! fallbacks ) {
		return rule;
	}
	return {
		...rule,
		use: rule.use.map( ( item ) => {
			const loader = typeof item === 'string' ? item : item.loader;
			const plugins =
				item.options &&
				item.options.postcssOptions &&
				item.options.postcssOptions.plugins;
			if (
				! loader ||
				! loader.includes( 'postcss-loader' ) ||
				! Array.isArray( plugins )
			) {
				return item;
			}
			return {
				...item,
				options: {
					...item.options,
					postcssOptions: {
						...item.options.postcssOptions,
						plugins: [ fallbacks, ...plugins ],
					},
				},
			};
		} ),
	};
}

/**
 * Keeps the pages output folder when another compiler cleans its own output.
 *
 * @param {Object} config      Webpack config.
 * @param {string} pagesFolder Pages output path relative to the config's output path.
 * @return {Object} The config, copied when changed.
 */
function keepPagesOutput( config, pagesFolder ) {
	const clean = config.output && config.output.clean;
	if ( ! clean ) {
		return config;
	}
	const previous = clean === true ? undefined : clean.keep;
	const prefix = pagesFolder.replace( /\\/g, '/' ) + '/';
	const keep = ( file ) => {
		const normalized = file.replace( /\\/g, '/' );
		if ( normalized.startsWith( prefix ) ) {
			return true;
		}
		if ( previous instanceof RegExp ) {
			return previous.test( normalized );
		}
		if ( typeof previous === 'string' ) {
			return normalized.startsWith( previous );
		}
		if ( typeof previous === 'function' ) {
			return previous( file );
		}
		return false;
	};
	return {
		...config,
		output: {
			...config.output,
			clean: { ...( clean === true ? {} : clean ), keep },
		},
	};
}

/**
 * Whether a config has at least one entry.
 *
 * @param {Object} config Webpack config.
 * @return {boolean} True when the config builds something.
 */
function hasEntries( config ) {
	const entry =
		typeof config.entry === 'function' ? config.entry() : config.entry;
	if ( ! entry ) {
		return false;
	}
	if ( typeof entry === 'string' || Array.isArray( entry ) ) {
		return entry.length > 0;
	}
	return Object.keys( entry ).length > 0;
}

/**
 * Adds the admin pages build to the wp-scripts webpack config.
 *
 * @param {Object|Object[]} defaultConfig        `@wordpress/scripts/config/webpack.config`.
 * @param {Object}          [options]
 * @param {string}          [options.source]     Pages source folder. Default `src/admin-pages`.
 * @param {string}          [options.output]     Pages output folder, inside the wp-scripts
 *                                               output folder. Default `<build>/admin-pages`.
 * @param {string}          [options.textDomain] Text domain. Default: the `name` in package.json, without a `@scope/` prefix.
 * @return {Object[]} The wp-scripts configs that have entries, plus the pages config.
 */
function withAdminPages( defaultConfig, options = {} ) {
	const configs = Array.isArray( defaultConfig )
		? defaultConfig
		: [ defaultConfig ];
	const scriptConfig =
		configs.find(
			( config ) => ! ( config.output && config.output.module )
		) || configs[ 0 ];

	const root = process.cwd();
	const buildPath = scriptConfig.output.path;
	const source = path.resolve( root, options.source || 'src/admin-pages' );
	const output = path.resolve(
		root,
		options.output || path.join( buildPath, 'admin-pages' )
	);
	const textDomain =
		options.textDomain ||
		// A scoped package name `@scope/name` gives the text domain `name`.
		JSON.parse(
			fs.readFileSync( path.join( root, 'package.json' ), 'utf8' )
		).name.replace( /^@[^/]+\//, '' );

	const pagesFolder = path.relative( buildPath, output );

	return [
		...configs
			.filter( hasEntries )
			.map( ( config ) => keepPagesOutput( config, pagesFolder ) ),
		createPagesConfig( scriptConfig, { source, output, textDomain } ),
	];
}

module.exports = {
	withAdminPages,
	AdminPagesPlugin,
	classifyRequest,
};
