/**
 * Settings page: a DataForm bound to the `my_plugin_settings` option through
 * the site entity of `@wordpress/core-data` (`/wp/v2/settings`).
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

/**
 * WordPress dependencies
 */
import { Page } from '@wordpress/admin-ui';
import { Button } from '@wordpress/components';
import { store as coreStore } from '@wordpress/core-data';
import { useDispatch, useSelect } from '@wordpress/data';
import { DataForm, useFormValidity } from '@wordpress/dataviews';
import { useMemo } from '@wordpress/element';
import { __ } from '@wordpress/i18n';
import { store as noticesStore } from '@wordpress/notices';
import { Notice, Stack } from '@wordpress/ui';

/**
 * Internal dependencies
 */
import '@wordpress/dataviews/build-style/style.css';
import './style.scss';

const OPTION = 'my_plugin_settings';

const FORM = {
	layout: { type: 'regular' },
	fields: [ 'notifications', 'perPage', 'defaultStatus' ],
};

/**
 * Returns the fields of the settings form.
 *
 * @return {Object[]} DataForm fields.
 */
function getFields() {
	return [
		{
			id: 'notifications',
			label: __( 'Email notifications', 'my-plugin' ),
			description: __(
				'Send an email when an item is published.',
				'my-plugin'
			),
			type: 'boolean',
			Edit: 'toggle',
		},
		{
			id: 'perPage',
			label: __( 'Items per page', 'my-plugin' ),
			type: 'integer',
			isValid: { required: true, min: 1, max: 100 },
		},
		{
			id: 'defaultStatus',
			label: __( 'Default status', 'my-plugin' ),
			type: 'text',
			elements: [
				{ value: 'draft', label: __( 'Draft', 'my-plugin' ) },
				{ value: 'published', label: __( 'Published', 'my-plugin' ) },
			],
		},
	];
}

function SettingsPage() {
	const fields = useMemo( getFields, [] );

	const { settings, hasEdits, isSaving } = useSelect( ( select ) => {
		const {
			getEditedEntityRecord,
			hasEditsForEntityRecord,
			isSavingEntityRecord,
		} = select( coreStore );
		const site = getEditedEntityRecord( 'root', 'site' );
		return {
			settings: site ? site[ OPTION ] : undefined,
			hasEdits: hasEditsForEntityRecord( 'root', 'site' ),
			isSaving: isSavingEntityRecord( 'root', 'site' ),
		};
	}, [] );

	const { editEntityRecord, saveEditedEntityRecord } =
		useDispatch( coreStore );
	const { createSuccessNotice, createErrorNotice } =
		useDispatch( noticesStore );

	const { validity, isValid } = useFormValidity(
		settings ?? {},
		fields,
		FORM
	);

	const save = async () => {
		try {
			await saveEditedEntityRecord( 'root', 'site', undefined, {
				throwOnError: true,
			} );
			createSuccessNotice( __( 'Settings saved.', 'my-plugin' ), {
				type: 'snackbar',
			} );
		} catch ( error ) {
			createErrorNotice(
				error?.message || __( 'Settings not saved.', 'my-plugin' ),
				{ type: 'snackbar' }
			);
		}
	};

	return (
		<Page
			hasPadding
			title={ __( 'Item settings', 'my-plugin' ) }
			subTitle={ __( 'Defaults for new items.', 'my-plugin' ) }
			actions={
				<Button
					variant="primary"
					size="compact"
					isBusy={ isSaving }
					disabled={ ! hasEdits || ! isValid || isSaving }
					accessibleWhenDisabled
					onClick={ save }
				>
					{ __( 'Save', 'my-plugin' ) }
				</Button>
			}
		>
			<Stack direction="column" gap="xl" className="my-plugin-settings">
				<Notice.Root intent="info">
					<Notice.Description>
						{ __(
							'Changes apply to items added after you save.',
							'my-plugin'
						) }
					</Notice.Description>
				</Notice.Root>
				{ settings && (
					<DataForm
						data={ settings }
						fields={ fields }
						form={ FORM }
						validity={ validity }
						onChange={ ( edits ) =>
							editEntityRecord( 'root', 'site', undefined, {
								[ OPTION ]: { ...settings, ...edits },
							} )
						}
					/>
				) }
			</Stack>
		</Page>
	);
}

export const stage = SettingsPage;
