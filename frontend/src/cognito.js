// Cognito sign-in with authorization code + PKCE. No client secret: this code runs in the browser.
const redirectUri = window.location.origin + '/'

const base64url = bytes => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
const random = () => base64url(crypto.getRandomValues(new Uint8Array(32)))

export async function signIn({ domain, client_id }) {
  const verifier = random()
  const state = random()
  sessionStorage.setItem('pkce', JSON.stringify({ verifier, state }))
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier))
  window.location.assign(domain + '/oauth2/authorize?' + new URLSearchParams({
    response_type: 'code', client_id, redirect_uri: redirectUri, scope: 'openid email', state,
    code_challenge: base64url(new Uint8Array(hash)), code_challenge_method: 'S256'
  }))
}

// Returns an access token when Cognito has just sent the user back, or null.
export async function finishSignIn({ domain, client_id }) {
  const params = new URLSearchParams(window.location.search)
  if (!params.has('code') && !params.has('error')) return null
  const saved = JSON.parse(sessionStorage.getItem('pkce') || 'null')
  sessionStorage.removeItem('pkce')
  window.history.replaceState(null, '', '/')
  if (params.has('error') || !saved || params.get('state') !== saved.state) throw new Error('No se pudo iniciar sesión. Inténtalo de nuevo.')
  const response = await fetch(domain + '/oauth2/token', {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'authorization_code', client_id, redirect_uri: redirectUri,
      code: params.get('code'), code_verifier: saved.verifier
    })
  })
  if (!response.ok) throw new Error('No se pudo iniciar sesión. Inténtalo de nuevo.')
  return (await response.json()).access_token
}

export function signOut({ domain, client_id }) {
  window.location.assign(domain + '/logout?' + new URLSearchParams({ client_id, logout_uri: redirectUri }))
}
