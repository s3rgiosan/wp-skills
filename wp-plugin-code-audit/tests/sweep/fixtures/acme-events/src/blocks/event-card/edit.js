export default function Edit( { attributes } ) {
	return <h3 dangerouslySetInnerHTML={ { __html: attributes.title } } />;
}
