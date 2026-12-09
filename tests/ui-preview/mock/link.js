import React from 'react';
export default function Link({ href, children, ...rest }) {
  return React.createElement('a', { href: '#' + href, ...rest, onClick: e => { e.preventDefault(); location.hash = href; } }, children);
}
