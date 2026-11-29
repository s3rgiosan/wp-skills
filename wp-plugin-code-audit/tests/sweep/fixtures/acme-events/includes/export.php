<?php
/**
 * CSV export. Reads the format at file scope.
 */

$acme_events_format = isset( $_GET['format'] ) ? $_GET['format'] : 'csv';

/**
 * Prints one CSV row.
 *
 * @param array $row Values.
 */
function acme_events_export_row( $row ) {
	echo implode( ',', $row );
}
