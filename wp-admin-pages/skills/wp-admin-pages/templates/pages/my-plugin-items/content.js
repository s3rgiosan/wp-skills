/**
 * Items page: a DataViews list with an Add modal, an Edit side panel, a
 * Delete action and an empty state. Items live in memory; the first set comes
 * from PHP through `window.myPluginItems`. The view is saved per user in the
 * core user preferences, except the page and the search.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * WordPress dependencies
 */
import { Page } from '@wordpress/admin-ui';
import { Button, Modal } from '@wordpress/components';
import { useDispatch } from '@wordpress/data';
import {
	DataForm,
	DataViews,
	filterSortAndPaginate,
	useFormValidity,
} from '@wordpress/dataviews';
import { useMemo, useState } from '@wordpress/element';
import { __, _n, sprintf } from '@wordpress/i18n';
import { store as noticesStore } from '@wordpress/notices';
import { EmptyState, Stack, Text } from '@wordpress/ui';
import { useView } from '@wordpress/views';

/**
 * Internal dependencies
 */
import '@wordpress/dataviews/build-style/style.css';
import './style.scss';

const DEFAULT_VIEW = {
	type: 'table',
	search: '',
	filters: [],
	page: 1,
	perPage: 10,
	sort: { field: 'date', direction: 'desc' },
	titleField: 'title',
	fields: [ 'status', 'date' ],
};

const DEFAULT_LAYOUTS = { table: {} };

const FORM = {
	layout: { type: 'regular' },
	fields: [ 'title', 'status', 'date' ],
};

const NEW_ITEM = { title: '', status: 'draft', date: '' };

/**
 * Returns the fields of an item.
 *
 * @return {Object[]} DataViews fields.
 */
function getFields() {
	return [
		{
			id: 'title',
			label: __( 'Title', 'my-plugin' ),
			type: 'text',
			enableGlobalSearch: true,
			enableHiding: false,
			isValid: { required: true },
		},
		{
			id: 'status',
			label: __( 'Status', 'my-plugin' ),
			type: 'text',
			elements: [
				{ value: 'draft', label: __( 'Draft', 'my-plugin' ) },
				{ value: 'published', label: __( 'Published', 'my-plugin' ) },
			],
			filterBy: { operators: [ 'isAny' ] },
		},
		{
			id: 'date',
			label: __( 'Date', 'my-plugin' ),
			type: 'date',
		},
	];
}

/**
 * Centered modal that creates an item.
 *
 * @param {Object}                 props
 * @param {Object[]}               props.fields   DataViews fields.
 * @param {(item: Object) => void} props.onSubmit Called with the new item's values.
 * @param {() => void}             props.onClose  Closes the modal.
 */
function AddItemModal( { fields, onSubmit, onClose } ) {
	const [ item, setItem ] = useState( NEW_ITEM );
	const { validity, isValid } = useFormValidity( item, fields, FORM );

	return (
		<Modal
			title={ __( 'Add item', 'my-plugin' ) }
			onRequestClose={ onClose }
			size="medium"
		>
			<form
				onSubmit={ ( event ) => {
					event.preventDefault();
					if ( isValid ) {
						onSubmit( item );
					}
				} }
			>
				<Stack direction="column" gap="xl">
					<DataForm
						data={ item }
						fields={ fields }
						form={ FORM }
						validity={ validity }
						onChange={ ( edits ) =>
							setItem( ( current ) => ( {
								...current,
								...edits,
							} ) )
						}
					/>
					<Stack direction="row" gap="sm" justify="flex-end">
						<Button
							__next40pxDefaultSize
							variant="tertiary"
							onClick={ onClose }
						>
							{ __( 'Cancel', 'my-plugin' ) }
						</Button>
						<Button
							__next40pxDefaultSize
							variant="primary"
							type="submit"
							disabled={ ! isValid }
							accessibleWhenDisabled
						>
							{ __( 'Add', 'my-plugin' ) }
						</Button>
					</Stack>
				</Stack>
			</form>
		</Modal>
	);
}

/**
 * Side panel that edits an item, opened from the Edit row action.
 *
 * @param {Object}                 props
 * @param {Object}                 props.item     The item to edit.
 * @param {Object[]}               props.fields   DataViews fields.
 * @param {(item: Object) => void} props.onSubmit Called with the edited item.
 * @param {() => void}             props.onClose  Closes the panel.
 */
function EditItemPanel( { item, fields, onSubmit, onClose } ) {
	const [ edits, setEdits ] = useState( {} );
	const data = { ...item, ...edits };
	const { validity, isValid } = useFormValidity( data, fields, FORM );

	return (
		<Modal
			overlayClassName="my-plugin-edit-panel"
			__experimentalHideHeader
			contentLabel={ __( 'Edit item', 'my-plugin' ) }
			focusOnMount="firstElement"
			onRequestClose={ onClose }
		>
			<div className="my-plugin-edit-panel__header">
				<Text variant="heading-lg" render={ <h2 /> }>
					{ __( 'Edit item', 'my-plugin' ) }
				</Text>
			</div>
			<div className="my-plugin-edit-panel__content">
				<DataForm
					data={ data }
					fields={ fields }
					form={ FORM }
					validity={ validity }
					onChange={ ( changes ) =>
						setEdits( ( current ) => ( {
							...current,
							...changes,
						} ) )
					}
				/>
			</div>
			<Stack
				direction="row"
				gap="sm"
				className="my-plugin-edit-panel__footer"
			>
				<Button
					__next40pxDefaultSize
					variant="secondary"
					onClick={ onClose }
				>
					{ __( 'Cancel', 'my-plugin' ) }
				</Button>
				<Button
					__next40pxDefaultSize
					variant="primary"
					disabled={ ! isValid }
					accessibleWhenDisabled
					onClick={ () => onSubmit( data ) }
				>
					{ __( 'Done', 'my-plugin' ) }
				</Button>
			</Stack>
		</Modal>
	);
}

/**
 * Body of the Delete action's confirmation modal.
 *
 * @param {Object}                    props
 * @param {Object[]}                  props.items      Items to delete.
 * @param {() => void}                props.closeModal Closes the modal.
 * @param {(items: Object[]) => void} props.onDelete   Deletes the items.
 */
function DeleteItemsConfirm( { items, closeModal, onDelete } ) {
	return (
		<Stack direction="column" gap="xl">
			<Text render={ <p /> }>
				{ items.length === 1
					? sprintf(
							/* translators: %s: item title. */
							__( 'Delete "%s"?', 'my-plugin' ),
							items[ 0 ].title
						)
					: sprintf(
							/* translators: %d: number of items. */
							_n(
								'Delete %d item?',
								'Delete %d items?',
								items.length,
								'my-plugin'
							),
							items.length
						) }
			</Text>
			<Stack direction="row" gap="sm" justify="flex-end">
				<Button
					__next40pxDefaultSize
					variant="tertiary"
					onClick={ closeModal }
				>
					{ __( 'Cancel', 'my-plugin' ) }
				</Button>
				<Button
					__next40pxDefaultSize
					variant="primary"
					isDestructive
					onClick={ () => {
						onDelete( items );
						closeModal();
					} }
				>
					{ __( 'Delete', 'my-plugin' ) }
				</Button>
			</Stack>
		</Stack>
	);
}

/**
 * Empty state of the list. The text depends on whether a search or a filter
 * hides the items; the Add button shows only when nothing is filtered.
 *
 * @param {Object}     props
 * @param {boolean}    props.isFiltered Whether a search or filter is active.
 * @param {() => void} props.onAdd      Opens the Add modal.
 */
function ItemsEmptyState( { isFiltered, onAdd } ) {
	return (
		<EmptyState.Root>
			<EmptyState.Title>
				{ isFiltered
					? __( 'No items found', 'my-plugin' )
					: __( 'No items yet', 'my-plugin' ) }
			</EmptyState.Title>
			<EmptyState.Description>
				{ isFiltered
					? __( 'Try another search or filter.', 'my-plugin' )
					: __( 'Add your first item to see it here.', 'my-plugin' ) }
			</EmptyState.Description>
			{ ! isFiltered && (
				<EmptyState.Actions>
					<Button variant="primary" size="compact" onClick={ onAdd }>
						{ __( 'Add item', 'my-plugin' ) }
					</Button>
				</EmptyState.Actions>
			) }
		</EmptyState.Root>
	);
}

function ItemsPage() {
	const [ items, setItems ] = useState(
		() => window.myPluginItems?.items ?? []
	);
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
	const [ isAdding, setIsAdding ] = useState( false );
	const [ editingId, setEditingId ] = useState( null );
	const { createSuccessNotice } = useDispatch( noticesStore );

	const fields = useMemo( getFields, [] );

	const { data, paginationInfo } = useMemo(
		() => filterSortAndPaginate( items, view, fields ),
		[ items, view, fields ]
	);

	const actions = useMemo(
		() => [
			{
				id: 'edit',
				label: __( 'Edit', 'my-plugin' ),
				isPrimary: true,
				callback: ( [ item ] ) => setEditingId( item.id ),
			},
			{
				id: 'delete',
				label: __( 'Delete', 'my-plugin' ),
				supportsBulk: true,
				modalHeader: __( 'Delete items', 'my-plugin' ),
				modalSize: 'small',
				RenderModal: ( { items: selected, closeModal } ) => (
					<DeleteItemsConfirm
						items={ selected }
						closeModal={ closeModal }
						onDelete={ ( deleted ) => {
							const ids = deleted.map( ( item ) => item.id );
							setItems( ( current ) =>
								current.filter(
									( item ) => ! ids.includes( item.id )
								)
							);
							// Boot renders snackbars: dispatch the notice only.
							createSuccessNotice(
								sprintf(
									/* translators: %d: number of items. */
									_n(
										'%d item deleted.',
										'%d items deleted.',
										deleted.length,
										'my-plugin'
									),
									deleted.length
								),
								{ type: 'snackbar' }
							);
						} }
					/>
				),
			},
		],
		[ createSuccessNotice ]
	);

	const editingItem = items.find( ( item ) => item.id === editingId );
	const isFiltered = !! view.search || !! view.filters?.length;

	return (
		<Page
			className="my-plugin-items"
			title={ __( 'Items', 'my-plugin' ) }
			subTitle={ __( 'Add, edit and delete items.', 'my-plugin' ) }
			actions={
				<Button
					variant="primary"
					size="compact"
					onClick={ () => setIsAdding( true ) }
				>
					{ __( 'Add item', 'my-plugin' ) }
				</Button>
			}
		>
			<DataViews
				data={ data }
				fields={ fields }
				view={ view }
				onChangeView={ updateView }
				actions={ actions }
				paginationInfo={ paginationInfo }
				defaultLayouts={ DEFAULT_LAYOUTS }
				getItemId={ ( item ) => String( item.id ) }
				empty={
					<ItemsEmptyState
						isFiltered={ isFiltered }
						onAdd={ () => setIsAdding( true ) }
					/>
				}
			/>
			{ isAdding && (
				<AddItemModal
					fields={ fields }
					onClose={ () => setIsAdding( false ) }
					onSubmit={ ( values ) => {
						const id =
							items.reduce(
								( max, item ) => Math.max( max, item.id ),
								0
							) + 1;
						setItems( ( current ) => [
							...current,
							{ ...values, id },
						] );
						setIsAdding( false );
						createSuccessNotice( __( 'Item added.', 'my-plugin' ), {
							type: 'snackbar',
						} );
					} }
				/>
			) }
			{ editingItem && (
				<EditItemPanel
					item={ editingItem }
					fields={ fields }
					onClose={ () => setEditingId( null ) }
					onSubmit={ ( edited ) => {
						setItems( ( current ) =>
							current.map( ( item ) =>
								item.id === edited.id ? edited : item
							)
						);
						setEditingId( null );
						createSuccessNotice( __( 'Item saved.', 'my-plugin' ), {
							type: 'snackbar',
						} );
					} }
				/>
			) }
		</Page>
	);
}

export const stage = ItemsPage;
