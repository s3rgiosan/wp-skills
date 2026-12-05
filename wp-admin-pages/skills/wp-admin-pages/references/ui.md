# UI: pages, components and patterns

Versions: `@wordpress/admin-ui` 3.3, `@wordpress/ui` 0.28, `@wordpress/dataviews` 22.2, `@wordpress/views` 3.3, `@wordpress/components` as loaded by WordPress 7.1. The first four are bundled into each page, so their npm version is the one the page runs. `@wordpress/components` comes from `window.wp.components`, the version of the running WordPress.

## Page

Wrap each stage in `Page` from `@wordpress/admin-ui`:

```jsx
<Page
	title={ __( 'Items', 'my-plugin' ) }
	subTitle={ __( 'Add, edit and delete items.', 'my-plugin' ) }
	actions={
		<Button variant="primary" size="compact" onClick={ openAdd }>
			{ __( 'Add item', 'my-plugin' ) }
		</Button>
	}
>
	<DataViews /* … */ />
</Page>
```

- `title`: the page heading (`h1` by default, `headingLevel` changes it).
- `subTitle`: one short line.
- `actions`: the primary action, a `Button variant="primary" size="compact"` from `@wordpress/components`.
- `hasPadding`: off on DataViews pages (DataViews pads itself), on for free content such as a settings form.
- `navigation` renders tab-style links. The admin submenu already links each page, so a page needs no tabs for its siblings.
- `route.js` `title()` sets the browser tab title and the screen reader announcement. Keep it equal to the `Page` title.

## Component choice

`@wordpress/use-recommended-components` (in `templates/eslint.config.cjs`) enforces the choice. The rule file is `node_modules/@wordpress/eslint-plugin/rules/use-recommended-components.js`; read it for the full lists of the installed version.

- `@wordpress/ui` allowlist, for example: `Stack`, `Text`, `Card`, `Notice`, `Link`, `EmptyState`, `Badge`, `Field`, `Fieldset`, `InputControl`, `SelectControl`, `SwitchControl`, `CheckboxControl`, `TextareaControl`, `Tabs`, `Tooltip`, `Spinner`, `Calendar`, `VisuallyHidden`.
- `@wordpress/ui` components marked "use with caution" (flagged unless `allowUseWithCaution` is on), for example `Button`, `Dialog`, `Drawer`, `Menu`, `Popover`, `AlertDialog`, `SearchableSelectControl`.
- `@wordpress/components` denylist with the replacement, for example: `__experimentalVStack` and `__experimentalHStack` to `Stack`, `__experimentalText` and `__experimentalHeading` to `Text`, `Card*` to `Card.*`, `Notice` to `Notice`, `ExternalLink` to `Link` with `openInNewTab`, `SelectControl` to `SelectControl`, `TextControl` to `InputControl`, `ToggleControl` to `SwitchControl`, `Spinner`, `Tooltip`, `TabPanel` and `Tabs` to their `@wordpress/ui` versions.
- Not flagged: `Button`, `Modal`, `DatePicker` and `ComboboxControl` from `@wordpress/components`.
- One value from a long list that the user searches by typing, such as the target of a merge: `ComboboxControl` from `@wordpress/components`, with `onFilterValueChange` for a server search. `SearchableChipSelectControl` holds several values.

`@wordpress/ui` notes:

- Compound components use dot syntax: `Card.Root`, `Card.Header`, `Card.Title`, `Card.Content`; `Notice.Root`, `Notice.Title`, `Notice.Description`, `Notice.Actions`; `EmptyState.Root`, `EmptyState.Visual`, `EmptyState.Icon`, `EmptyState.Title`, `EmptyState.Description`, `EmptyState.Actions`.
- `Stack`: `direction` (`row` by default), `gap` (`xs`, `sm`, `md`, `lg`, `xl`, `2xl`, `3xl`, the `--wpds-dimension-gap-*` scale), `justify`, `align`, `wrap`.
- `Text`: `variant` (`heading-2xl` … `heading-sm`, `body-xl` … `body-sm`); `render={ <h2 /> }` sets the element.
- `Card.Title` renders a `div`; pass `render={ <h2 /> }` for a heading.
- `Notice.Root` takes `intent`: `neutral`, `info`, `warning`, `success` or `error`.
- `Link` takes `openInNewTab`.
- `SelectControl` takes a required `label` and `items` of `{ value, label }`.

## List page

`templates/pages/my-plugin-items/content.js` is a complete list page. The parts:

### Data and view

```js
const { data, paginationInfo } = useMemo(
	() => filterSortAndPaginate( items, view, fields ),
	[ items, view, fields ]
);
```

`filterSortAndPaginate` handles in-memory data. A list fed by REST or abilities follows "Server data" below.

Fields: `id`, `label`, `type` (`text`, `integer`, `number`, `date`, `datetime`, `boolean`, `email`, `url` and others), `elements` for a fixed list of values (DataForm renders a select), `enableGlobalSearch`, `enableHiding`, `filterBy: { operators: [ 'isAny' ] }`, `isValid: { required: true, min, max, pattern … }`. Build fields inside the component (`useMemo`), so `__()` runs after the translations load.

Validation with `useFormValidity()`: a field with a non-empty `elements` list gets the `elements` rule by default, and that rule marks an empty value as not valid (in `@wordpress/dataviews` 22.2 it checks `[].concat( value )`, so `undefined` and `null` fail). Without care, an optional select or an empty multi-value field keeps the form invalid:

- Start every array field of a new item as `[]`.
- Give an optional single-value field with `elements` `isValid: { elements: false }`.
- Mark the fields that must have a value with `isValid: { required: true }`.

### Saved view

Save each list's view per user with `useView` from `@wordpress/views`. It keeps the view in the `@wordpress/preferences` store under the scope `core/views`. WordPress saves that store in the user meta `<blog prefix>persisted_preferences`: core adds an inline script to the `wp-preferences` script that connects the store to the server, on every page that loads the script. The add-on loads `@wordpress/preferences` as the `wp-preferences` script, so a boot page needs no PHP for this, and the saved view applies in every browser the user signs in on. The add-on fails the build when an imported package is missing, so install both: `npm install @wordpress/views @wordpress/preferences`.

```js
import { useView } from '@wordpress/views';

const [ queryParams, setQueryParams ] = useState( { page: 1, search: '' } );
const { view, updateView } = useView( {
	kind: 'my-plugin',
	name: 'items',
	slug: 'all',
	defaultView: DEFAULT_VIEW,
	defaultLayouts: DEFAULT_LAYOUTS,
	queryParams,
	onChangeQueryParams: setQueryParams,
} );

// <DataViews view={ view } onChangeView={ updateView } defaultLayouts={ DEFAULT_LAYOUTS } … />
```

- `kind`, `name` and `slug` make the preference key `dataviews-<kind>-<name>-<slug>`. Give each list its own key, for example one per post type when one component serves several lists.
- `useView` saves every view property that the user changed, such as columns, sort, layout, page size and filters. It never saves `page` and `search`: they come from `queryParams` on every render, whatever `defaultView` holds. Keep them in state or in the URL and pass `onChangeQueryParams`, so the pager and the search box work.
- Keep `defaultView`, `defaultLayouts` and `activeViewOverrides` the same objects between renders: module constants, or `useMemo` when they depend on props. A new object on every render gives a new `view` on every render, and an effect that depends on `view` then requests the list again after each response.
- A filter that a link sets, such as `?status=draft`, stays out of the saved view, because a saved filter replaces the link's filter on every later visit. Keep the filters in local state and save the rest:

  ```js
  // Reads the link's filter, for example ?status=draft.
  const filtersFromUrl = () => {
  	const status = getQueryArg( window.location.href, 'status' );
  	return status ? [ { field: 'status', operator: 'isAny', value: [ status ] } ] : [];
  };

  const [ filters, setFilters ] = useState( filtersFromUrl );
  const { view: savedView, updateView } = useView( { /* … as above */ } );
  const view = useMemo( () => ( { ...savedView, filters } ), [ savedView, filters ] );
  const onChangeView = ( next ) => {
  	setFilters( next.filters ?? [] );
  	updateView( { ...next, filters: DEFAULT_VIEW.filters } );
  };
  ```

  `getQueryArg` comes from `@wordpress/url`. `isModified` from this hook then ignores the filters, because they are never saved.
- A filter that the user must not remove goes in `activeViewOverrides: { filters: [ { field, operator, value, isLocked: true } ] }`. `useView` applies a locked filter on top of the view and never saves it. The local-filters snippet above replaces `view.filters`, so on a page that uses both, start the `filters` state with the locked filters as well.
- `isModified` and `resetToDefault()` come from the same hook, for a "Reset view" action.

### Custom field controls

An array field (`type: 'array'`) renders a `FormTokenField` by default. That control fits free text with no list of values. A multi-value field whose values come from a list (taxonomy terms, tags, status flags) uses a dropdown: `SearchableChipSelectControl` from `@wordpress/ui`, which shows the selected values as chips and filters the list as the user types. When the user may create values, as with an open taxonomy, the list ends with an "Add" entry. A fixed set, such as status flags, has no "Add" entry.

A field takes the control through `Edit`, a component that DataForm renders with `{ data, field, onChange, hideLabelFromVision, validity }` (`DataFormControlProps` in `@wordpress/dataviews` `src/types/field-api.ts`; the built-in controls are in `src/components/dataform-controls/`). Read the value with `field.getValue( { item: data } )` and report a change with `onChange( field.setValue( { item: data, value } ) )`.

In the control below, `value` holds item objects, `isItemEqualToValue` compares them by `value`, and the "Add" entry is a `creatable` item that `onValueChange` replaces with the new value. The "Add" entry stays hidden while the typed name matches a listed label in any letter case, so the list never gets two values that differ only in case:

```jsx
import { useState } from '@wordpress/element';
import { __, sprintf } from '@wordpress/i18n';
import { SearchableChipSelectControl } from '@wordpress/ui';

const CREATE_VALUE = '\u0000create';
const normalise = ( text ) => text.trim().toLocaleLowerCase();

function ListSelect( { data, field, onChange, hideLabelFromVision, canCreate } ) {
	const [ inputValue, setInputValue ] = useState( '' );
	const [ created, setCreated ] = useState( [] );
	const elements = [ ...( field.elements ?? [] ), ...created ];
	const value = ( field.getValue( { item: data } ) ?? [] ).map(
		( selected ) =>
			elements.find( ( element ) => element.value === selected ) ?? {
				value: selected,
				label: selected,
			}
	);

	const name = inputValue.trim();
	const isKnown = elements.some(
		( element ) => normalise( element.label ) === normalise( name )
	);
	const items = [ ...elements ];
	if ( canCreate && name && ! isKnown ) {
		items.push( {
			value: CREATE_VALUE,
			/* translators: %s: name of the new value. */
			label: sprintf( __( 'Add "%s"', 'my-plugin' ), name ),
			creatable: true,
		} );
	}

	const onValueChange = ( selected ) => {
		let next = selected.filter( ( item ) => item.value !== CREATE_VALUE );
		if ( next.length !== selected.length ) {
			const added = { value: name, label: name };
			setCreated( ( current ) => [ ...current, added ] );
			setInputValue( '' );
			next = [ ...next, added ];
		}
		onChange(
			field.setValue( {
				item: data,
				value: next.map( ( item ) => item.value ),
			} )
		);
	};

	return (
		<SearchableChipSelectControl
			label={ field.label }
			hideLabelFromVision={ hideLabelFromVision }
			description={ field.description }
			items={ items }
			value={ value }
			onValueChange={ onValueChange }
			inputValue={ inputValue }
			onInputValueChange={ setInputValue }
			isItemEqualToValue={ ( item, selected ) =>
				item.value === selected.value
			}
		/>
	);
}

const CreatableSelect = ( props ) => <ListSelect { ...props } canCreate />;
const FixedSelect = ( props ) => <ListSelect { ...props } canCreate={ false } />;

// In the fields list:
{
	id: 'genres',
	label: __( 'Genres', 'my-plugin' ),
	type: 'array',
	elements: genreNames.map( ( genre ) => ( { value: genre, label: genre } ) ),
	Edit: CreatableSelect,
	isValid: { elements: false },
},
{
	id: 'status',
	label: __( 'Status', 'my-plugin' ),
	type: 'array',
	elements: [
		{ value: 'draft', label: __( 'Draft', 'my-plugin' ) },
		{ value: 'ready', label: __( 'Ready', 'my-plugin' ) },
	],
	Edit: FixedSelect,
},
```

An array field whose values may fall outside `elements` needs `isValid: { elements: false }`. The default `elements` rule marks such a value as not valid.

For taxonomy terms:

- Pass the term names to the page with the `<prefix>_admin_page_data` filter, and list only the terms that the current user may see.
- Send term names, not IDs, to the endpoint that saves the item. The server finds each term by name and creates a missing one: `get_term_by( 'name', wp_slash( $name ), $taxonomy )`, then `wp_insert_term( wp_slash( $name ), $taxonomy )`. Neither function checks capabilities, so the endpoint's own permission check decides who creates terms.
- Decode term names before they go to the page. WordPress stores a name such as `Rock & Roll` as `Rock &amp; Roll` (the `pre_term_name` filters), and React shows the stored text as is. `wp_specialchars_decode( $name, ENT_QUOTES )` restores it.
- After a save, add the saved names to the field's `elements`, so the next form and the list filters offer the new terms without a page reload.

### Server data

A DataViews list fed by REST or abilities maps the view to a query, passes `paginationInfo` from the response, sets `isLoading`, and drops a response that arrives after a newer view change. The `isCurrent` flag in the effect cleanup does the last part:

```js
useEffect( () => {
	let isCurrent = true;
	setIsLoading( true );

	apiFetch( {
		path: addQueryArgs( '/my-plugin/v1/items', {
			page: view.page,
			per_page: view.perPage,
			search: view.search,
			orderby: view.sort?.field,
			order: view.sort?.direction,
		} ),
	} )
		.then( ( result ) => {
			if ( isCurrent ) {
				setRows( result.items );
				setPaginationInfo( {
					totalItems: result.total,
					totalPages: result.pages,
				} );
			}
		} )
		.catch( ( error ) => {
			if ( isCurrent ) {
				createErrorNotice( error.message, { type: 'snackbar' } );
			}
		} )
		.finally( () => isCurrent && setIsLoading( false ) );

	return () => {
		isCurrent = false;
	};
}, [ view, reloadKey, createErrorNotice ] );
```

Pass `data={ rows }`, `paginationInfo` and `isLoading` to `DataViews`. An action that changes data calls `setReloadKey( ( key ) => key + 1 )` to reload the list. A core REST collection reports its totals in the `X-WP-Total` and `X-WP-TotalPages` headers, which `apiFetch` returns when it runs with `parse: false`.

### Errors and busy state

Every request has an error path, and every busy state resets:

- A list action or a row action shows its error in a snackbar: `createErrorNotice( error.message, { type: 'snackbar' } )`.
- A form in a modal or side panel shows its error in a `Notice` from `@wordpress/ui` (`intent="error"`) above the fields. The form stays open, so the user can correct the values and save again.
- A confirmation in `RenderModal`, such as Delete, closes and shows its error in a snackbar, because the modal holds nothing to correct.
- Reset the busy state in `finally`. When a successful save closes the form, the component unmounts and React ignores the state update.
- An action on several items reloads the list in `finally`, because some requests can succeed before one fails.

```js
const remove = async ( items ) => {
	setIsBusy( true );
	try {
		await Promise.all(
			items.map( ( item ) =>
				apiFetch( { path: `/my-plugin/v1/items/${ item.id }`, method: 'DELETE' } )
			)
		);
		createSuccessNotice( __( 'Items deleted.', 'my-plugin' ), { type: 'snackbar' } );
	} catch ( error ) {
		createErrorNotice( error.message, { type: 'snackbar' } );
	} finally {
		setIsBusy( false );
		reload();
	}
};
```

### Actions

DataViews 22 actions are objects with `id`, `label`, and either `callback( items, { registry, onActionPerformed } )` or `RenderModal( { items, closeModal, onActionPerformed } )`. Other keys: `isPrimary` (a visible button in the row), `supportsBulk`, `isEligible( item )`, `disabled`, `modalHeader`, `modalSize`, `hideModalHeader`, `modalFocusOnMount`. Set `isDestructive` on the `Button` inside `RenderModal`.

On devices with hover, DataViews shows the primary row action only while the row is hovered or focused. It hides the action with `.dataviews-view-table tr .dataviews-item-actions .components-button:not(.dataviews-all-actions-button)` (specificity 0,4,1). To keep it visible, add a selector scoped to the page, one class stronger:

```scss
.my-plugin-items .dataviews-view-table tr .dataviews-item-actions .components-button:not(.dataviews-all-actions-button) {
	opacity: 1;
}
```

### Add: centered modal

A `Modal` from `@wordpress/components` with `title`, `size="medium"`, a `DataForm` and Cancel / Add buttons in a `form`. `useFormValidity( item, fields, form )` returns `{ validity, isValid }`: pass `validity` to `DataForm` and disable the submit button until `isValid`.

### Edit: side panel

The same `Modal`, docked to the right edge:

```jsx
<Modal
	overlayClassName="my-plugin-edit-panel"
	__experimentalHideHeader
	contentLabel={ __( 'Edit item', 'my-plugin' ) }
	focusOnMount="firstElement"
	onRequestClose={ onClose }
>
	<div className="my-plugin-edit-panel__header">…</div>
	<div className="my-plugin-edit-panel__content"><DataForm … /></div>
	<Stack direction="row" gap="sm" className="my-plugin-edit-panel__footer">
		Cancel / Done
	</Stack>
</Modal>
```

- With the header hidden, the `Modal` has no visible title, so `contentLabel` gives the dialog its accessible name.
- Open it from an action `callback` that stores the item ID in state. A `RenderModal` action renders its own `Modal` with the title as its label and no `contentLabel`.
- The page ships the panel CSS (`templates/pages/my-plugin-items/style.scss`): the overlay aligns the frame to the end, the frame is 400px wide (`--wpds-dimension-surface-width-md`) and full height with a margin, it slides in unless the user prefers reduced motion, the content scrolls, and the footer sticks to the bottom with full-width buttons. The rules live in the page's own `style.scss`.

### Empty state

```jsx
<DataViews
	/* … */
	empty={
		<EmptyState.Root>
			<EmptyState.Title>{ isFiltered ? __( 'No items found', 'my-plugin' ) : __( 'No items yet', 'my-plugin' ) }</EmptyState.Title>
			<EmptyState.Description>{ /* … */ }</EmptyState.Description>
			{ ! isFiltered && <EmptyState.Actions>{ /* Add button */ }</EmptyState.Actions> }
		</EmptyState.Root>
	}
/>
```

`isFiltered` is `!! view.search || !! view.filters?.length`.

### Notices

```js
const { createSuccessNotice } = useDispatch( noticesStore );
createSuccessNotice( __( 'Item added.', 'my-plugin' ), { type: 'snackbar' } );
```

Boot renders the snackbar list, so each notice shows once. A page that also renders `SnackbarList` shows each snackbar twice. For a message that stays on the page, render a `Notice` from `@wordpress/ui`.

## Settings page

`templates/pages/my-plugin-settings/content.js` binds a `DataForm` to one object option through the core-data site entity (`/wp/v2/settings`):

```php
register_setting(
	'my-plugin',
	'my_plugin_settings',
	array(
		'type'         => 'object',
		'default'      => array( 'notifications' => false, 'perPage' => 10, 'defaultStatus' => 'draft' ),
		'show_in_rest' => array(
			'schema' => array(
				'type'                 => 'object',
				'additionalProperties' => false,
				'properties'           => array(
					'notifications' => array( 'type' => 'boolean' ),
					'perPage'       => array( 'type' => 'integer', 'minimum' => 1, 'maximum' => 100 ),
					'defaultStatus' => array( 'type' => 'string', 'enum' => array( 'draft', 'published' ) ),
				),
			),
		),
	)
);
```

Register it on `init`, so it exists for both the admin and the REST API. `/wp/v2/settings` needs `manage_options`.

In the page:

- Read with `getEditedEntityRecord( 'root', 'site' )[ 'my_plugin_settings' ]`, `hasEditsForEntityRecord( 'root', 'site' )` and `isSavingEntityRecord( 'root', 'site' )`.
- Write each change with `editEntityRecord( 'root', 'site', undefined, { my_plugin_settings: { ...settings, ...edits } } )`.
- Save with `saveEditedEntityRecord( 'root', 'site', undefined, { throwOnError: true } )` in a `try` block: a snackbar on success, an error snackbar with the message on failure.
- The Save button sits in `Page` `actions`, disabled until there are edits and the form is valid.
- Preload `/wp/v2/settings` in `page.json`, so the form renders without a REST request.
- `Edit: 'toggle'` renders a boolean field as a toggle.
