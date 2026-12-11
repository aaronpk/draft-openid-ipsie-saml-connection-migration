---
title: "SAML Connection Migration to OpenID Connect"
abbrev: "SAML Connection Migration"
category: info

docname: draft-openid-ipsie-saml-connection-migration-latest
submissiontype: "independent"
number:
date:
v: 3
# area: AREA
workgroup: IPSIE Working Group
keyword:
 - openid
 - ipsie
 - saml
 - openid connect
 - migration
 - single sign-on
 - enterprise
venue:
  group: IPSIE
  type: Working Group
  mail: openid-specs-ipsie@lists.openid.net
  arch: https://openid.net/wg/ipsie/
  github: "aaronpk/draft-openid-ipsie-saml-connection-migration"
  latest: "https://aaronpk.github.io/draft-openid-ipsie-saml-connection-migration/draft-openid-ipsie-saml-connection-migration.html"

author:
 -
    fullname: Aaron Parecki
    organization: Okta
    email: aaron@parecki.com

normative:
  RFC6749:
  RFC7519:
  RFC7523:
  RFC7515:
  RFC7591:
  RFC7636:
  RFC8414:
  RFC8628:
  RFC8725:
  RFC9126:
  RFC9207:
  RFC9493:
  I-D.ietf-oauth-client-id-metadata-document:
  I-D.ietf-oauth-identity-assertion-authz-grant:
  IANA.oauth-parameters:
  IANA.jwt:
  IANA.media-types:

  OpenID.Core:
    title: OpenID Connect Core 1.0 incorporating errata set 2
    target: https://openid.net/specs/openid-connect-core-1_0.html
    date: December 15, 2023
    author:
      - ins: N. Sakimura
      - ins: J. Bradley
      - ins: M. Jones
      - ins: B. de Medeiros
      - ins: C. Mortimore

  OpenID.Discovery:
    title: OpenID Connect Discovery 1.0 incorporating errata set 2
    target: https://openid.net/specs/openid-connect-discovery-1_0.html
    date: December 15, 2023
    author:
      - ins: N. Sakimura
      - ins: J. Bradley
      - ins: M. Jones
      - ins: E. Jay

  OpenID.Registration:
    title: OpenID Connect Dynamic Client Registration 1.0 incorporating errata set 2
    target: https://openid.net/specs/openid-connect-registration-1_0.html
    date: December 15, 2023
    author:
      - ins: N. Sakimura
      - ins: J. Bradley
      - ins: M. Jones

  OASIS.saml-core-2.0-os:
    title: Assertions and Protocol for the OASIS Security Assertion Markup Language (SAML) V2.0
    target: https://docs.oasis-open.org/security/saml/v2.0/saml-core-2.0-os.pdf
    date: March 2005
    author:
      - ins: S. Cantor
      - ins: J. Kemp
      - ins: R. Philpott
      - ins: E. Maler

  OASIS.saml-metadata-2.0-os:
    title: Metadata for the OASIS Security Assertion Markup Language (SAML) V2.0
    target: https://docs.oasis-open.org/security/saml/v2.0/saml-metadata-2.0-os.pdf
    date: March 2005
    author:
      - ins: S. Cantor
      - ins: J. Moreh
      - ins: R. Philpott
      - ins: E. Maler

informative:
  RFC6838:
  RFC9700:
  I-D.ietf-oauth-deferred-token-response:

  FEDSETUP-CONFIG:
    title: "FedSetup: Automated Federation Configuration"
    target: https://datatracker.ietf.org/doc/draft-tamm-express-configuration/
    date: false
    author:
      - ins: S. Tamm
    seriesinfo:
      Internet-Draft: draft-tamm-express-configuration

--- abstract

This specification defines a way to replace an existing SAML 2.0 single sign-on connection between a service provider and an identity provider with an OpenID Connect connection between the same two parties, without an administrator re-registering the application or copying credentials. The trust already established by the SAML connection is used to authenticate the new OpenID Connect client registration, and the SAML name identifier is carried in ID Tokens so that existing user accounts are preserved.

--- middle

# Introduction

Many enterprise single sign-on connections still use SAML 2.0 {{OASIS.saml-core-2.0-os}}. Moving one to OpenID Connect {{OpenID.Core}} currently requires an administrator at the identity provider to register a new client, an administrator at the application to enter the resulting credentials, and some out-of-band plan for making sure users are matched to the accounts they already have. Each step is manual and each is an opportunity for error, so migrations are postponed.

A SAML connection already contains what is needed to do this automatically:

* The service provider holds the identity provider's entity ID and signing certificate.
* The identity provider holds the service provider's entity ID and Assertion Consumer Service URL.
* Both sides agree on a name identifier for each user.

This specification uses those three things. The service provider asks the identity provider to create an OpenID Connect client that replaces a named SAML service provider. The identity provider binds the new client to the service provider's registered web origin, obtains the administrator's approval, and returns the client configuration in a response signed with its SAML signing key, which the service provider verifies with the certificate it already has. ID Tokens issued to the new client carry the user's SAML name identifier in the `sub_id` claim so that the service provider can find the existing account.

The client can be described in two ways: by reference, using a Client ID Metadata Document {{I-D.ietf-oauth-client-id-metadata-document}}, or by value, in which case the identity provider issues a client identifier and the service provider registers its public key when it collects the response. Either way the client authenticates with a key it already holds and no shared secret needs to be issued.

## Conventions and Terminology

{::boilerplate bcp14-tagged}

Identity Provider (IdP):
: A single party operating both a SAML 2.0 identity provider and an OpenID Provider (OP).

Service Provider (SP):
: The application. It is a SAML service provider before migration and an OpenID Connect Relying Party (RP) after it.

SAML Connection:
: The SP's record of the IdP (entity ID, SSO URL, signing certificate) together with the IdP's record of the SP (entity ID, Assertion Consumer Service URL, name identifier format).

Migrated Client:
: An OAuth client that the IdP has linked to a SAML service provider record as that service provider's replacement. {{request}} through {{response}} define one way to create a Migrated Client; {{continuity}} applies to every Migrated Client, however the link was established ({{other-mechanisms}}).

# Overview

~~~ ascii-art
  SP Admin's                Service                     Identity
   Browser                  Provider                    Provider
      |                        |                            |
      |  click "Migrate"       |                            |
      |----------------------->|  (1) discovery             |
      |                        |--------------------------->|
      |                        |  (2) push request          |
      |                        |--------------------------->|
      |                        |      request_uri           |
      |                        |<---------------------------|
      |  (3) request_uri       |                            |
      |<-----------------------|                            |
      |---------------------------------------------------->|
      |                        |     (4) approval           |
      |  (5) code, state, iss  |                            |
      |<----------------------------------------------------|
      |----------------------->|  (6) code + code_verifier  |
      |                        |--------------------------->|
      |                        |  (7) signed response       |
      |                        |<---------------------------|
      |                        |  verify with SAML cert     |
      |                        |  store as pending          |
      |  (8) test, then activate                            |
~~~

1. The SP locates the IdP's OpenID Provider and confirms the two are the same party ({{discovery}}).
2. The SP sends the migration request directly to the IdP, which validates it against its record of the SP and returns a `request_uri` ({{request}}).
3. The SP redirects the administrator to the IdP's migration endpoint with the `request_uri` ({{processing}}).
4. The IdP asks the administrator to approve. If the person at the SP is not an administrator at the IdP, the IdP can hold the request for one who is, and the SP collects the result later without the browser ({{deferred}}).
5. The IdP creates the Migrated Client and redirects back with a code.
6. The SP redeems the code ({{token-request}}).
7. The IdP returns the client configuration as a JWT signed with its SAML signing key ({{response}}).
8. The SP tests and activates the new connection, for all users at once or in stages ({{cutover}}). On each user's first OpenID Connect sign-in, the SP links the account using `sub_id` ({{continuity}}).

# Discovery {#discovery}

The SP needs to find the OpenID Provider operated by its SAML IdP, and to know that the two really are the same party. Each therefore names the other.

## OpenID Provider Metadata {#op-metadata}

An IdP supporting this specification includes the following in its OpenID Provider metadata {{OpenID.Discovery}} {{RFC8414}}:

`saml_migration_request_endpoint`:
: REQUIRED. URL of the endpoint to which the SP sends a migration request.

`saml_migration_endpoint`:
: REQUIRED. URL of the endpoint to which the administrator's user agent is sent with the resulting `request_uri`.

`saml_migration_token_endpoint`:
: REQUIRED. URL of the endpoint at which a migration code is redeemed.

`saml_idp_entity_id`:
: OPTIONAL. The SAML entity ID of the identity provider operated by the same party as this issuer. An IdP that uses one SAML entity ID for all of the issuer's service providers SHOULD include it. An IdP that uses a different SAML entity ID for each service provider omits it.

`saml_migration_deferred_supported`:
: OPTIONAL. Boolean. `true` if the IdP can hold a migration request for an administrator's approval ({{deferred}}). Default is `false`.

`saml_migration_client_id_metadata_document_supported`:
: OPTIONAL. Boolean. `true` if a Client ID Metadata Document URL is accepted as the `client_id` of a migration request. Default is `false`. This is distinct from `client_id_metadata_document_supported`, which says such clients are accepted without prior arrangement at the authorization endpoint.

~~~ json
{
  "issuer": "https://idp.example/",
  "saml_migration_request_endpoint": "https://idp.example/saml/migrate/request",
  "saml_migration_endpoint": "https://idp.example/saml/migrate",
  "saml_migration_token_endpoint": "https://idp.example/saml/migrate/token",
  "saml_idp_entity_id": "https://idp.example/saml/metadata",
  "saml_migration_deferred_supported": true,
  "saml_migration_client_id_metadata_document_supported": true
}
~~~

Many IdPs use a different SAML entity ID for each service provider while operating a single issuer for the tenant. No value in the OP metadata can describe them, so for these IdPs the entity ID is confirmed only by the migration response, which names the entity ID of the connection it was issued for ({{response}}).

## SAML Metadata Extension {#saml-metadata}

The IdP's SAML metadata {{OASIS.saml-metadata-2.0-os}} includes, in the `<md:Extensions>` element of its `<md:EntityDescriptor>`, an `<mig:OpenIDProvider>` element whose `issuer` attribute is the OpenID Provider issuer identifier. The namespace is `urn:ietf:params:xml:ns:saml-connection-migration`.

~~~ xml
<md:EntityDescriptor entityID="https://idp.example/saml/metadata">
  <md:Extensions>
    <mig:OpenIDProvider
        xmlns:mig="urn:ietf:params:xml:ns:saml-connection-migration"
        issuer="https://idp.example/"/>
  </md:Extensions>
  ...
~~~

## Service Provider Processing

The SP:

1. Obtains the issuer from the IdP's SAML metadata if it has a metadata URL for the connection. Otherwise it obtains the issuer from the administrator.
2. Retrieves the OP metadata for that issuer and validates it as required by {{OpenID.Discovery}}.
3. If the metadata contains `saml_idp_entity_id`, MUST verify that it is identical to the IdP entity ID of the SAML connection being migrated, and MUST NOT continue if it is not. If the metadata does not contain it, the SP continues.

The issuer obtained in step 1 is a hint only, and the check in step 3 only catches a mistaken issuer early. It is the signature on the migration response, together with the `saml_idp_entity_id` claim inside it ({{response-validation}}), that establishes the relationship; the SAML metadata does not need to be signed.

# Migration Request {#request}

The migration request does not travel through the browser. As with a pushed authorization request {{RFC9126}}, the SP sends it directly to the IdP and receives a reference, and only the reference is passed through the administrator's user agent. The client description is therefore not limited by URL length, cannot be altered by the user, and does not appear in browser history or logs.

The SP makes a POST request to `saml_migration_request_endpoint` with a JSON object as the body (`Content-Type: application/json`) containing:

`saml_sp_entity_id`:
: REQUIRED. The SAML entity ID of the service provider whose connection is being migrated.

`redirect_uri`:
: REQUIRED. Where the user agent is sent after approval. This is an endpoint of the migration flow, not necessarily one of the client's OpenID Connect redirect URIs.

`state`:
: REQUIRED. An opaque value bound to the administrator's session at the SP.

`code_challenge`, `code_challenge_method`:
: REQUIRED. As defined in {{RFC7636}}. `code_challenge_method` MUST be `S256`.

`completion_mode`:
: OPTIONAL. A space-separated list of values. The value `deferred` says the SP is able to collect the result of the migration later, by polling, if the IdP holds the request for an administrator ({{deferred}}). The IdP MUST ignore values it does not recognize.

and exactly one of:

`client_id`:
: A Client ID Metadata Document URL ({{by-reference}}).

`client_metadata`:
: A JSON object of client metadata as defined in {{RFC7591}} ({{by-value}}).

A client described by reference that has a key also authenticates the request, by adding:

`client_assertion_type`, `client_assertion`:
: A client assertion as described in {{client-assertion}}. REQUIRED when `client_id` is present and the Client ID Metadata Document's `token_endpoint_auth_method` is `private_key_jwt`; MUST NOT be sent otherwise.

No other request is authenticated: an SP described by value has no credentials at the IdP, and what the IdP knows about it is the SAML service provider record ({{request-authentication}}).

~~~
POST /saml/migrate/request HTTP/1.1
Host: idp.example
Content-Type: application/json

{
  "saml_sp_entity_id": "https://app.example/t/acme",
  "redirect_uri": "https://app.example/t/acme/migrate/callback",
  "state": "af0ifjsldkj",
  "code_challenge": "ZrabVY7y1SRjmkwmN9vFGe0dSb69z7KTuUNXRulwbqY",
  "code_challenge_method": "S256",
  "client_metadata": {
    "client_name": "Acme on app.example",
    "redirect_uris": ["https://app.example/t/acme/oidc/callback"],
    "initiate_login_uri": "https://app.example/t/acme/oidc/initiate",
    "token_endpoint_auth_method": "private_key_jwt"
  }
}
~~~

## Client Described by Reference {#by-reference}

When `client_id` is present, the IdP retrieves the Client ID Metadata Document as described in {{I-D.ietf-oauth-client-id-metadata-document}}. In addition to the requirements there, the document MUST contain:

`saml_sp_entity_id`:
: The SAML entity ID of the service provider this client replaces.

`initiate_login_uri`:
: The client's login initiation endpoint, as defined in {{OpenID.Registration}} ({{third-party-login}}).

The IdP MUST reject the request unless the document's `saml_sp_entity_id` is identical to the `saml_sp_entity_id` of the request. This is the client's own statement, published at a URL it controls, that it is the successor of that service provider.

~~~ json
{
  "client_id": "https://app.example/t/acme/client-metadata",
  "client_name": "Acme on app.example",
  "redirect_uris": ["https://app.example/t/acme/oidc/callback"],
  "initiate_login_uri": "https://app.example/t/acme/oidc/initiate",
  "grant_types": ["authorization_code"],
  "response_types": ["code"],
  "token_endpoint_auth_method": "private_key_jwt",
  "jwks_uri": "https://app.example/client-jwks",
  "saml_sp_entity_id": "https://app.example/t/acme"
}
~~~

No client secret is issued. The client authenticates with `private_key_jwt` {{RFC7523}} or is a public client.

### Authenticating the Request {#client-assertion}

Unlike a client described by value, a client described by reference that uses `private_key_jwt` has a credential the IdP can check before migration: the key in its Client ID Metadata Document. Such a client MUST authenticate the migration request and the code redemption request ({{token-request}}), as a confidential client does at a pushed authorization request endpoint ({{Section 2.1 of RFC9126}}).

In the migration request, which is a JSON object, `client_assertion_type` and `client_assertion` are members of that object. In the code redemption request they are form parameters, as in {{RFC7523}}.

`client_assertion_type`:
: `urn:ietf:params:oauth:client-assertion-type:jwt-bearer`.

`client_assertion`:
: A JWT as defined for client authentication in {{RFC7523}}, with `iss` and `sub` set to the Client ID Metadata Document URL and `aud` set to the IdP's issuer identifier. It contains `exp`, which SHOULD be no more than five minutes after the time of issue, and `jti`.

The IdP MUST verify the assertion with a key from the Client ID Metadata Document or its `jwks_uri`, and MUST verify that `iss` and `sub` are identical to the `client_id` of the request. It SHOULD reject an assertion whose `jti` it has already seen. Because the `client_id` URL and the `jwks_uri` have the origin of the Assertion Consumer Service URL ({{request-validation}}), a valid assertion shows that the request was sent by a party holding a key published at the SP's origin ({{request-authentication}}).

~~~
POST /saml/migrate/request HTTP/1.1
Host: idp.example
Content-Type: application/json

{
  "saml_sp_entity_id": "https://app.example/t/acme",
  "redirect_uri": "https://app.example/t/acme/migrate/callback",
  "state": "af0ifjsldkj",
  "code_challenge": "ZrabVY7y1SRjmkwmN9vFGe0dSb69z7KTuUNXRulwbqY",
  "code_challenge_method": "S256",
  "client_id": "https://app.example/t/acme/client-metadata",
  "client_assertion_type":
    "urn:ietf:params:oauth:client-assertion-type:jwt-bearer",
  "client_assertion": "eyJhbGciOiJFUzI1NiIsImtpZCI6IjIwMjYtMDEifQ..."
}
~~~

A public client described by reference has no key, and its requests are not authenticated.

## Client Described by Value {#by-value}

When `client_metadata` is present, it MUST contain `redirect_uris` and `initiate_login_uri` ({{third-party-login}}), and MAY contain `client_name`, `token_endpoint_auth_method` and other {{RFC7591}} metadata the IdP supports. The IdP assigns a `client_id`.

The RECOMMENDED `token_endpoint_auth_method` is `private_key_jwt`. A client requesting it supplies its public key in one of two ways:

* `jwks_uri` in `client_metadata`, subject to the origin rule of {{request-validation}};
* otherwise, it MUST send the key in the `jwks` parameter when redeeming the code ({{token-request}}). The IdP creates the client on approval with no key, so that nothing can authenticate as it until the code is redeemed.

Either way the key comes from a party that controls the SP's origin: it is fetched from there, or registered by whoever received the code there ({{key-registration}}). For that reason `client_metadata` MUST NOT contain `jwks`, and the IdP MUST reject a request in which it does: a key named in the request would be chosen by whoever sent the request, and the request is not authenticated.

An IdP MAY also support `client_secret_basic` and `client_secret_post` for SPs that cannot sign client assertions, in which case it generates a `client_secret` and returns it in the response.

## Validating the Request {#request-validation}

On receiving a migration request the IdP MUST:

1. Find the SAML service provider record whose entity ID is `saml_sp_entity_id`.
2. Verify that each of the following has the same origin (scheme, host and port) as the Assertion Consumer Service URL registered for the service provider ({{origin-binding}}):
   * `redirect_uri`;
   * every entry in the client's `redirect_uris`;
   * the client's `initiate_login_uri`, which MUST be present;
   * the `client_id` URL, if the client is described by reference;
   * the client's `jwks_uri`, if it has one.
3. For a client described by reference, perform the checks in {{by-reference}}. For a client described by value, verify that `client_metadata` does not contain `jwks` ({{by-value}}).
4. For a client described by reference whose `token_endpoint_auth_method` is `private_key_jwt`, verify the client assertion ({{client-assertion}}). For any other client, verify that the request contains no client assertion.

The origin check of step 2 comes before any key is used, so that the assertion is only ever verified with a key fetched from the SP's origin.

If the client assertion is missing or invalid, the IdP responds with HTTP status 401 and the `invalid_client` error code. If any other check fails, or the request is malformed, the IdP responds with HTTP status 400 and a JSON error as in {{Section 2.3 of RFC9126}}, using the `invalid_request` error code. The error is returned to the SP, which reports it to its administrator; nothing has been shown to a user at the IdP.

Otherwise the IdP stores the request and responds with HTTP status 201 and a JSON object containing:

`request_uri`:
: REQUIRED. A reference to the stored request, for use at `saml_migration_endpoint`. It MUST contain a value that cannot be guessed, as required of the `request_uri` in {{Section 2.2 of RFC9126}}.

`expires_in`:
: REQUIRED. The lifetime of the `request_uri` in seconds. It needs to be long enough for the administrator to sign in at the IdP, and SHOULD NOT exceed ten minutes.

~~~
HTTP/1.1 201 Created
Content-Type: application/json
Cache-Control: no-store

{
  "request_uri": "urn:ietf:params:oauth:request_uri:6esc_11ACC5bwc014ltc14eY22c",
  "expires_in": 300
}
~~~

# Identity Provider Processing {#processing}

The SP sends the administrator's user agent to `saml_migration_endpoint` with a single query parameter:

`request_uri`:
: REQUIRED. The value returned from `saml_migration_request_endpoint`.

~~~
GET /saml/migrate?request_uri=urn%3Aietf%3Aparams%3Aoauth%3Arequest_uri%3A
  6esc_11ACC5bwc014ltc14eY22c HTTP/1.1
Host: idp.example
~~~

The IdP MUST ignore any other parameter: everything about the request is taken from what the SP sent directly. If the `request_uri` is unknown, expired or already used, the IdP MUST display an error and MUST NOT redirect anywhere. The IdP authenticates the user. A `request_uri` leads to at most one approval, immediate or deferred, and the IdP MUST NOT accept it again after the user has been redirected to `redirect_uri`.

The IdP then determines whether the user is authorized to administer that service provider. If not, it MUST NOT ask the user for approval: it either displays an error without redirecting, or defers the request for an administrator as described in {{deferred}}.

For an authorized user, the IdP shows the administrator the service provider being replaced and the client that will be created, and asks for approval. On approval the IdP creates the Migrated Client, records its link to the service provider, and redirects to `redirect_uri` with:

`code`:
: A single-use code with a short lifetime (RECOMMENDED: no more than five minutes).

`state`:
: The value from the request.

`iss`:
: The issuer identifier, as in {{RFC9207}}.

If the administrator declines, the IdP redirects with `error=access_denied`, `state` and `iss`.

If the service provider has been migrated before, the IdP SHOULD replace the previous Migrated Client rather than accumulate clients, and SHOULD tell the administrator it is doing so.

The IdP MUST NOT disable the SAML service provider as a consequence of migration. Removing it is a separate, later decision by the administrator ({{cutover}}).

## Deferred Approval {#deferred}

The person who administers the application at the SP is often not an administrator at the IdP. An IdP MAY accept a migration request presented by such a user and hold it for one of its own administrators. The SP then learns the outcome by polling the endpoint at which it redeems the code, in the manner of a deferred token response {{I-D.ietf-oauth-deferred-token-response}}: the administrator of the SP does not need to return to the IdP.

An IdP defers a request only if all of the following are true:

* the request's `completion_mode` contains `deferred`;
* the client authenticates with `private_key_jwt`, so that the SP can prove it is the party collecting the result ({{sec-deferred}});
* the user presenting the `request_uri` is not authorized to administer the service provider.

The IdP tells the user that the request will wait for an administrator, and redirects to `redirect_uri` with `code`, `state` and `iss` exactly as it would after an approval. No Migrated Client has been created.

When the SP redeems the code ({{token-request}}), the IdP validates the request as usual, including any `jwks` parameter, which it keeps with the request. Instead of a migration response it returns HTTP status 400 with a JSON object containing:

`error`:
: REQUIRED. `authorization_pending`, as defined in {{RFC8628}}.

`deferral_code`:
: REQUIRED. A value that represents the pending request, with at least 128 bits of entropy.

`expires_in`:
: REQUIRED. The lifetime of the `deferral_code` in seconds (for example, seven days).

`interval`:
: REQUIRED. The minimum number of seconds the SP waits between polling requests.

`client_id`:
: The client identifier the IdP has reserved for the client. REQUIRED for a client described by value. Nothing can use this identifier until the migration is approved.

~~~
HTTP/1.1 400 Bad Request
Content-Type: application/json
Cache-Control: no-store

{
  "error": "authorization_pending",
  "deferral_code": "LRGidcSAeVs_xYpEDt5pNx0A0TBr7qPHbh_Se6pfdf4",
  "expires_in": 604800,
  "interval": 300,
  "client_id": "client_9de4b7aca192eec2"
}
~~~

Only now does the IdP present the request to users who are authorized to administer the service provider. It shows who presented the request, the service provider being replaced and the client that would be created, and the administrator approves or declines. A request whose code was never redeemed is never shown.

### Polling {#polling}

The SP polls by making a POST request to `saml_migration_token_endpoint` with `application/x-www-form-urlencoded` parameters:

`deferral_code`:
: REQUIRED. The value from the deferred response.

`client_assertion_type`:
: REQUIRED. `urn:ietf:params:oauth:client-assertion-type:jwt-bearer`.

`client_assertion`:
: REQUIRED. A JWT as defined for client authentication in {{RFC7523}}, with `iss` and `sub` set to the client identifier (the Client ID Metadata Document URL, or the `client_id` of the deferred response) and `aud` set to the IdP's issuer identifier. It is signed with a key of the client: one in the Client ID Metadata Document or its `jwks_uri`, in the `jwks_uri` of the request, or in the `jwks` sent when the code was redeemed.

The IdP MUST verify the assertion against the keys of the client the `deferral_code` belongs to, and MUST reject the request with `invalid_client` if it fails. It then responds:

* If no decision has been made, with `authorization_pending`. `deferral_code`, `expires_in` and `interval` are not repeated.
* If the SP is polling faster than `interval`, with `slow_down`, as defined in {{RFC8628}}. The SP MUST then increase its interval by at least five seconds.
* If an administrator declined, with `access_denied`. The `deferral_code` is no longer valid.
* If the `deferral_code` has expired, with `expired_token`.
* If an administrator approved, by repeating the checks of {{request-validation}} against its current record of the service provider. If they fail it responds with `invalid_grant`. Otherwise it creates the Migrated Client, records its link to the service provider, invalidates the `deferral_code`, and returns the migration response of {{response}}.

The Migrated Client is created when the response is returned, not when the administrator approves, so that an approval nobody collects changes nothing at the IdP.

An SP that receives `authorization_pending` leaves the SAML connection as it is, stores the `deferral_code` with the connection, and tells its administrator that the IdP's administrator needs to approve. It MUST NOT poll more often than `interval`. When it receives the migration response it validates it as in {{response-validation}} and continues as for an immediate approval.

An SP MUST NOT send `completion_mode` with `deferred` unless it is able to poll. If a request cannot be deferred, the IdP displays an error to a user who is not authorized, as described in {{processing}}.

# Redeeming the Code {#token-request}

The SP MUST verify `state` and MUST verify that `iss` is the issuer it sent the request to. It then makes a POST request to `saml_migration_token_endpoint` with `application/x-www-form-urlencoded` parameters:

`code`:
: REQUIRED. The code received.

`code_verifier`:
: REQUIRED. The PKCE verifier {{RFC7636}}.

`redirect_uri`:
: REQUIRED. Identical to the value in the migration request.

`jwks`:
: A JWK Set containing the client's public key or keys. REQUIRED when the Migrated Client was described by value, uses `private_key_jwt` and has no `jwks_uri` ({{by-value}}); MUST NOT be sent otherwise. The IdP MUST reject a set that contains private key parameters.

`client_assertion_type`, `client_assertion`:
: A client assertion as described in {{client-assertion}}. REQUIRED when the migration request was authenticated; MUST NOT be sent otherwise. The IdP MUST verify it against the keys of the client the code was issued for, and MUST reject the request with `invalid_client` if it is missing or invalid.

For any other client the request carries no client authentication: a client described by value has no credentials until this exchange completes. The code is bound to the requester by PKCE, which is also what ensures that only the party that started the migration can register a key for the client. A client that authenticates still sends `code_verifier`.

~~~
POST /saml/migrate/token HTTP/1.1
Host: idp.example
Content-Type: application/x-www-form-urlencoded

code=95d41e6752d6...&code_verifier=dBjftJeZ4CVP...
&redirect_uri=https%3A%2F%2Fapp.example%2Ft%2Facme%2Fmigrate%2Fcallback
&jwks=%7B%22keys%22%3A%5B%7B%22kty%22%3A%22EC%22%2C%22crv%22%3A%22P-256%22...
~~~

If the request was deferred, the response is the one described in {{deferred}}.

The IdP MUST invalidate the code on first use, whether or not the request succeeds. Errors are returned as in {{Section 5.2 of RFC6749}}, using `invalid_grant` for an unknown, expired or used code, a `redirect_uri` mismatch, or a failed PKCE check, and `invalid_client` for a missing or invalid client assertion.

# Migration Response {#response}

A successful response has media type `application/jwt` and is a JWT {{RFC7519}} signed {{RFC7515}} with **the private key the IdP uses to sign SAML assertions for this service provider**.

The JOSE header contains:

`typ`:
: REQUIRED. `saml-migration-response+jwt`.

`alg`:
: REQUIRED. An asymmetric algorithm compatible with the SAML signing key. `none` MUST NOT be used.

`x5t#S256`:
: RECOMMENDED. Thumbprint of the SAML signing certificate, to let an SP that holds several certificates for the IdP select one.

The claims are:

`iss`:
: REQUIRED. The OpenID Provider issuer identifier.

`aud`:
: REQUIRED. The service provider's SAML entity ID.

`iat`, `exp`, `jti`:
: REQUIRED. `exp` SHOULD be no more than five minutes after `iat`.

`saml_idp_entity_id`:
: REQUIRED. The entity ID the IdP uses as the issuer of SAML assertions to this service provider. This is the value for this connection, whether or not the OP metadata contains `saml_idp_entity_id`.

`saml_sp_entity_id`:
: REQUIRED. The service provider's SAML entity ID.

`client_id`:
: REQUIRED. The client identifier of the Migrated Client. For a client described by reference this is the Client ID Metadata Document URL.

`token_endpoint_auth_method`:
: REQUIRED. The authentication method registered for the client.

`redirect_uris`:
: REQUIRED. The redirect URIs registered for the client.

`initiate_login_uri`:
: REQUIRED. The login initiation endpoint registered for the client ({{third-party-login}}).

`jwks`:
: The JWK Set registered for the client. REQUIRED when the key was sent in the code redemption request.

`client_secret`:
: The client secret. Present only for a client described by value that requested a secret-based authentication method.

~~~ json
{
  "typ": "saml-migration-response+jwt",
  "alg": "RS256",
  "x5t#S256": "qTFJ__AtCn218lOsSKRy-8oImCA_EbQ3YZbTXKs39ZU"
}
.
{
  "iss": "https://idp.example/",
  "aud": "https://app.example/t/acme",
  "iat": 1796917577,
  "exp": 1796917877,
  "jti": "974a14202542cdeab3084c1b7b3363d0",
  "saml_idp_entity_id": "https://idp.example/saml/metadata",
  "saml_sp_entity_id": "https://app.example/t/acme",
  "client_id": "client_9de4b7aca192eec2",
  "token_endpoint_auth_method": "private_key_jwt",
  "redirect_uris": ["https://app.example/t/acme/oidc/callback"],
  "initiate_login_uri": "https://app.example/t/acme/oidc/initiate",
  "jwks": {
    "keys": [{
      "kty": "EC", "crv": "P-256", "kid": "19yPJqwSMvk",
      "x": "dyFlNSr_8aFQUfEwqhGuWTekAyIn1wXbmTNxuNAUuAg",
      "y": "zee2V-DTNCwhfBgeESKbDCN6pdb-FzQ7zcLYsnW1LfU"
    }]
  }
}
~~~

## Validating the Response {#response-validation}

The SP MUST:

1. Verify the `typ` header and reject `alg` values it does not expect, following {{RFC8725}}.
2. Verify the signature using the IdP signing certificate **stored in the SAML connection being migrated**. Keys obtained any other way, including from the OP's `jwks_uri`, MUST NOT be used.
3. Verify that `iss` is the issuer the request was sent to, that `saml_idp_entity_id` is the connection's IdP entity ID, and that `aud` is its own SAML entity ID for this connection.
4. Verify `exp`.
5. For a client described by reference, verify that `client_id` is the URL it sent and that no `client_secret` is present. For a response collected by polling ({{polling}}), verify that `client_id` is the one in the deferred response.
6. If it sent `jwks`, verify that `token_endpoint_auth_method` is `private_key_jwt`, that the `jwks` claim contains the key it sent, and that no `client_secret` is present.
7. Verify that `initiate_login_uri` is the login initiation endpoint it asked for.

Step 2 is what makes the migration safe: the party that configures the OpenID Connect connection is proven to hold the key the SP already accepts SAML assertions from. An SP that trusts SAML certificates only until their expiry or subject to other policy applies the same policy here.

When the client authenticates with `private_key_jwt`, by either description, the response contains nothing confidential. A response carrying a `client_secret` is protected only by TLS; it is not additionally encrypted. This is one reason `private_key_jwt` is RECOMMENDED.

# Identity Continuity {#continuity}

Accounts at the SP are keyed by the SAML name identifier; OpenID Connect identifies the user by `iss` and `sub`. To connect them, the IdP includes the `sub_id` claim in the Subject Identifier Format `saml-nameid`, as defined in {{I-D.ietf-oauth-identity-assertion-authz-grant}} and {{RFC9493}}, in every ID Token issued to a Migrated Client:

~~~ json
{
  "iss": "https://idp.example/",
  "sub": "28140f3042fbb1cf8d0ea95e29354ab5",
  "aud": "client_ef023619b10beb71",
  "sub_id": {
    "format": "saml-nameid",
    "issuer": "https://idp.example/saml/metadata",
    "nameid": "alice@acme.example",
    "nameid_format":
      "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"
  }
}
~~~

The `nameid`, `nameid_format` and, where used, `name_qualifier`, `sp_name_qualifier` and `sp_provided_id` members MUST be exactly what the IdP would place in a SAML assertion for that user to the linked service provider at that moment. This holds for pairwise and persistent identifiers too: the value is the one for that service provider. The IdP MUST NOT include a `saml-nameid` `sub_id` derived from one service provider in tokens for a client linked to another.

A transient name identifier (`urn:oasis:names:tc:SAML:2.0:nameid-format:transient`) identifies a session, not an account, so there is nothing to link. The IdP MUST NOT send a `saml-nameid` `sub_id` for a service provider that uses the transient format, and the SP MUST NOT link an account using a `sub_id` whose `nameid_format` is transient. An SP that receives transient name identifiers finds its accounts by an attribute, and continuity for it depends on the IdP releasing the equivalent claim.

The IdP SHOULD also include it in Identity Assertion JWT Authorization Grants whose audience can be associated with the Migrated Client.

When the SP receives an ID Token over an OpenID Connect connection that it has recorded as replacing a SAML connection, it:

1. Looks for an account keyed by `iss` and `sub`. If found, it is used.
2. Otherwise, if `sub_id` is present, has format `saml-nameid`, has an `issuer` identical to the IdP entity ID of the SAML connection that was replaced, and (when the connection fixes one) a matching `nameid_format`, the SP looks for an account keyed by `nameid` within that connection. If found, it records `iss` and `sub` on that account and uses it.
3. Otherwise applies its normal policy for unknown users.

An IdP MAY issue to a Migrated Client a `sub` that is itself the name identifier, for example where that identifier is persistent and specific to the service provider. Such an IdP still sends `sub_id`, and the SP still links through step 2: the SP MUST NOT find an account by comparing `sub` alone with stored name identifiers, because `sub` carries neither the format nor the SAML issuer that says which name identifier it is. Once step 2 has recorded `iss` and `sub`, later sign-ins are resolved by step 1 whatever the value of `sub`.

The SP MUST ignore a `sub_id` whose `issuer` is anything else, and MUST NOT use this procedure on a connection that it has not recorded as replacing a SAML connection. It records that replacement only after validating a migration response ({{response-validation}}) or meeting the requirement of {{other-mechanisms}}. The SP SHOULD retain the name identifier on the account so that reverting to SAML ({{cutover}}) finds the same account.

Attribute mappings and group claims are out of scope; an SP that depends on SAML attributes needs the IdP to release equivalent claims.

# Sign-In Started by the Identity Provider {#third-party-login}

Users of a SAML connection often start from the IdP: they choose the application in the IdP's launcher, and the IdP sends an assertion to the SP without having been asked for one. OpenID Connect has no unsolicited response. Its equivalent is Third Party Initiated Login (Section 4 of {{OpenID.Core}}), in which the IdP sends the user to an endpoint at the SP, and the SP then makes an ordinary authentication request to the IdP.

Without it, an IdP whose users start there could not sign them in to a Migrated Client at all. It is also the only way for the IdP to choose the protocol for an individual user, which a staged cutover depends on ({{staged}}). For these reasons:

* The SP MUST support Third Party Initiated Login as defined in Section 4 of {{OpenID.Core}}, and MUST include its login initiation endpoint as `initiate_login_uri` {{OpenID.Registration}} in the metadata of the client it describes ({{by-reference}}, {{by-value}}).
* The IdP checks that `initiate_login_uri` has the origin of the Assertion Consumer Service URL ({{request-validation}}) and returns it in the migration response ({{response}}).
* The IdP MAY start a sign-in to a Migrated Client by redirecting the user to `initiate_login_uri` with `iss` set to its issuer identifier. It MAY include `login_hint` and `target_link_uri`.

~~~
GET /t/acme/oidc/initiate?iss=https%3A%2F%2Fidp.example%2F HTTP/1.1
Host: app.example
~~~

On receiving a request at its login initiation endpoint, the SP MUST verify that `iss` is the issuer of an OpenID Connect connection it holds for that endpoint, and that its administrator has enabled sign-in over that connection, for all users or as part of a staged cutover ({{cutover}}). If so, it makes an authentication request to that issuer, passing on `login_hint` if one was received. Otherwise it MUST NOT make an authentication request. A connection that is only pending is not enabled.

The SP MUST NOT redirect to a `target_link_uri` that is not on its own origin.

A request to the login initiation endpoint is not evidence of anything ({{sec-third-party-login}}). The user is signed in only by the ID Token that results, which the SP validates as it does any other.

# Cutover and Rollback {#cutover}

This specification deliberately separates creating the OpenID Connect connection from using it. The SP SHOULD:

* store the result of a migration as a pending connection alongside the working SAML connection;
* let the administrator complete a sign-in over the pending connection that reports which existing account it would resolve to, without changing any account;
* switch sign-in to OpenID Connect only on an explicit action by the administrator, whether for all users at once or for some of them first ({{staged}});
* retain the SAML connection so it can be restored without contacting the IdP.

Because the IdP keeps the SAML service provider enabled, rollback is purely a decision at the SP. The IdP administrator removes the service provider once the SP no longer needs it.

## Staged Cutover {#staged}

Switching every user at the same moment is the simplest cutover, but it is not the only one. Some users MAY be moved to OpenID Connect while the rest continue to sign in with SAML, and the remainder moved later. Nothing in this specification requires an SP or an IdP to support this, and nothing in the protocol needs to change for it: the two connections exist side by side, the IdP does not disable the SAML service provider, and accounts are linked one at a time, on each user's first OpenID Connect sign-in ({{continuity}}).

An SP generally cannot choose the protocol for each user, because it does not know who is signing in until the IdP has told it. The IdP can. When a user starts from the IdP, the IdP uses Third Party Initiated Login ({{third-party-login}}) for the users it has moved to OpenID Connect and SAML for everyone else. Which users those are is the IdP's decision, and it is not signalled in this protocol.

The SP's part of a staged cutover is therefore a single explicit action by its administrator: to accept OpenID Connect sign-ins that the IdP starts, while sign-ins started at the SP continue to use SAML.

A sign-in started at the SP during a staged cutover uses SAML, unless the SP happens to know who the user is before redirecting, for example because it asks for an email address first. The IdP SHOULD therefore keep SAML sign-in working for the users it has moved until the cutover is complete. Otherwise those users can reach the application only by starting from the IdP.

While a cutover is staged, the same user can arrive over either protocol, for example by starting from the IdP one day and from the SP the next, or after being moved to OpenID Connect and back. An SP that offers a staged cutover therefore needs both protocols to resolve to the same account. Retaining the name identifier on a linked account, as {{continuity}} recommends, is what provides this: an assertion for a user who has already signed in over OpenID Connect still finds their account.

A staged cutover ends when the administrator switches the remaining users, by the same explicit action as any other cutover. The SP SHOULD make it visible to the administrator that a staged cutover is in progress, so that a connection is not left accepting both protocols indefinitely ({{downgrade}}).

# Starting the Migration at the Identity Provider {#idp-initiated}

An IdP may offer its own administrators a "migrate" action on a service provider. Since the IdP cannot know the SP's endpoints, an SP that supports this publishes, in its SAML metadata `<md:Extensions>`, an element

~~~ xml
<mig:MigrationInitiation
    xmlns:mig="urn:ietf:params:xml:ns:saml-connection-migration"
    Location="https://app.example/t/acme/migrate"/>
~~~

The IdP redirects the administrator to `Location` with an `iss` parameter. The SP authenticates the user as an administrator of the connection, treats `iss` as the hint of {{discovery}}, and begins the flow of {{request}}. Nothing in this redirect is trusted; it only saves a click. `Location` MUST have the same origin as the Assertion Consumer Service URL.

# Use with Other Configuration Mechanisms {#other-mechanisms}

The request and response defined in {{request}} through {{response}} are for parties whose only relationship is the SAML connection. Where the IdP and the SP already share an authenticated channel for configuring connections, such as {{FEDSETUP-CONFIG}}, the OpenID Connect client can be created and linked to the service provider over that channel instead, and the migration endpoints are not needed. {{continuity}} and {{cutover}} apply in the same way.

A mechanism that replaces a SAML connection without the signed response of {{response}} MUST give the SP equivalent assurance that the OpenID Provider is operated by the party that operates the SAML identity provider. A channel on which the same authenticated party manages both the SAML and the OpenID Connect configuration of one connection provides this. A statement in the OpenID Provider's own metadata does not ({{mix-up}}).

# Security Considerations

## Origin Binding {#origin-binding}

The IdP has never authenticated the SP: in SAML the only thing it knows is where it sends assertions. That URL is therefore the anchor. Requiring every URL of the new client to share the Assertion Consumer Service origin means a Migrated Client can only ever deliver authorization codes and migration responses to the web origin that already receives the SAML assertions. A request naming a victim's `saml_sp_entity_id` with the attacker's redirect URIs is rejected before the administrator sees anything.

Origin is a coarse boundary. In multi-tenant SPs that distinguish tenants by path, one tenant's administrator could describe a client whose redirect URIs belong to another tenant on the same origin. This is mitigated by the IdP's requirement that the approving user administers the named service provider, and by the SP generating the request itself rather than accepting client descriptions from its tenants. IdPs MAY apply a stricter rule, such as a common path prefix with the entity ID.

## Request Authentication {#request-authentication}

A migration request for a client described by reference that uses `private_key_jwt` is authenticated ({{client-assertion}}). The key is one published at the origin of the Assertion Consumer Service URL, so the IdP knows that such a request was sent by a party in control of the origin to which it already sends assertions. Nobody else can have a request for that client stored, shown to an administrator or approved, and a code issued for it is of no use to anyone else, even together with the PKCE verifier. The assertion shows who sent the request; it is still the origin rule that ties that sender to the SAML service provider.

Any other migration request is not authenticated: before migration, an SP described by value, or one that is a public client, has no credential that the IdP could check. Anyone can send such a request and obtain a `request_uri`, but an attacker who then gets an IdP administrator to open it succeeds only in having that administrator approve a client bound to the SP's own origin. The code is delivered to that origin with a `state` the SP did not issue, so the SP discards it and the attacker, who holds the PKCE verifier, never receives the code. SPs that sign SAML authentication requests MAY additionally be required by the IdP to sign the migration request with the same key, sending it as a JWT; this specification does not define that further.

An attacker cannot avoid authentication by describing by value a client that the SP publishes by reference: the result would be a different client, with an identifier the IdP assigns, that the SP never learns of. That request is nonetheless one the SP did not send, and an administrator who approves it leaves the IdP with a Migrated Client the SP knows nothing about. An IdP MAY therefore accept only authenticated requests, for all service providers or for those it chooses, and SHOULD accept only authenticated requests for a service provider whose current Migrated Client was created by one.

Sending the request directly means the user at the IdP cannot change what the SP asked for, and what the administrator approves is exactly what the SP sent. Unless the request is authenticated, it does not tell the IdP who sent it.

## The Request Endpoint

Because `saml_migration_request_endpoint` accepts unauthenticated requests from anyone, and has to retrieve a Client ID Metadata Document before it can verify an authenticated one, the IdP SHOULD limit the rate of requests, the size of a request and the number of stored requests for each service provider, and SHOULD keep `request_uri` lifetimes short. A request for an entity ID the IdP does not know is rejected, which lets a caller learn whether an entity ID is registered with that issuer. Entity IDs are not secret, and are disclosed in every SAML request and assertion, but an IdP concerned about this MAY accept such a request and reject its `request_uri` when it is presented.

The SP MUST bind `state` to the administrator's session and MUST accept the callback only in that session, to prevent an attacker from injecting the result of a migration they performed at their own IdP account.

## Deferred Approval {#sec-deferred}

With deferred approval ({{deferred}}) the IdP's administrator approves a request presented by someone the IdP cannot verify to be the SP's administrator. Origin binding still guarantees that the client delivers only to the SP's origin, but, unless the request was authenticated ({{client-assertion}}), not that the SP asked for it. The IdP MUST show the administrator who presented the request, and the administrator is expected to confirm it the way they would a request to set up the connection by hand. An IdP MAY limit who can have requests deferred, for example to users assigned to the service provider, and SHOULD limit how many requests can be waiting for each user and each service provider.

A `deferral_code` can be valid for days, and the SP has no credential at the IdP with which to protect it. Requiring each polling request to be signed with the client's key is what binds it: a stolen `deferral_code` is of no use without that key. This is why requests for clients that authenticate with a secret are not deferred.

Whose key that is depends on how the client was described. For a client described by reference, or by value with a `jwks_uri`, the key is fetched from the SP's origin, so only the SP can collect the result, whoever presented the request. For a client whose key is registered at redemption ({{by-value}}), the key belongs to whoever redeemed the code, and the code was delivered in the browser of the user who presented the request. The approving administrator is then trusting that user with the client's key: a user acting without the SP could obtain a client that holds a key of their choosing and, where a Migrated Client already exists, replace it. Such a client still cannot receive other users' authorization codes. An IdP MAY defer only requests for clients whose keys come from the SP's origin, or only requests that were authenticated.

A request is shown to an administrator only after its code has been redeemed. A request that somebody pushed and had an unsuspecting user open therefore never reaches an administrator: its code goes to the SP, which did not ask for it and does not redeem it.

Time passes between the request and its approval. The IdP repeats its checks when the result is collected, so that a service provider whose Assertion Consumer Service URL has changed, or which has been removed, is not migrated on the strength of an old request. The `interval` and the `slow_down` error bound the cost of polling to the IdP.

## Mix-Up and Substitution {#mix-up}

An attacker who controls the SAML metadata hint or the administrator's typing can point the SP at a different OpenID Provider. The `saml_idp_entity_id` check in {{discovery}}, where the OP metadata allows it, stops honest mismatches early, but an attacker's OP can claim any entity ID or none. The signature check in {{response-validation}} is what defeats this: an attacker's OP cannot produce a response that verifies under the genuine IdP's SAML certificate. SPs MUST therefore complete response validation before storing any part of the OP's configuration, and MUST take the endpoints for the new connection from the metadata of the issuer named in the validated response.

The `aud` claim prevents a response obtained for one service provider from being used to configure another that trusts the same IdP certificate.

## Key Strength and Reuse

This protocol makes the SAML signing key authoritative for client registration, in addition to assertions. That does not expand what a holder of the key can do, since they can already assert any identity to the SP, but it does mean the OpenID Connect connection is no stronger than the SAML one was at the moment of migration. The explicit `typ` prevents a migration response from being confused with any other JWT, and a JWT cannot be mistaken for an XML signature.

Using a key published for one protocol to verify an object of another is normally something to avoid, and this specification does it in exactly one place. The migration response is the only object the SP verifies with the SAML certificate, and it does so once, to establish that the OpenID Provider belongs to the party behind the SAML connection. The SP MUST NOT use the SAML certificate to verify ID Tokens or any other JWT, and MUST NOT accept a migration response signed with a key from the OP's `jwks_uri`. After migration, the OpenID Connect connection is verified only with keys from the OP's metadata, which rotate independently of the SAML key. The IdP does not publish the SAML key in its `jwks_uri` on account of this specification, and MUST NOT sign migration responses with its ID Token signing key unless the two are already the same key.

## Key Registration {#key-registration}

A key sent in the code redemption request is accepted on the strength of the code and the PKCE verifier alone, and the code is delivered only to the SP's origin. This is why a key cannot be named in the migration request itself ({{by-value}}): that request is not authenticated, so a client created from a request the SP did not send would hold a key of the sender's choosing. A key is instead either fetched from the SP's origin, with `jwks_uri` or a Client ID Metadata Document, or registered at redemption. An attacker who obtains both the code and the verifier could register their own key for the client. The SP would detect this, since the signed response would not contain its key and the SP's own redemption would fail with the code already used, and the client would still deliver authorization codes only to the SP's origin; but the IdP SHOULD keep code lifetimes short and MUST enforce single use. The IdP does not require proof of possession of the private key: a client that registers a key it does not hold harms only itself.

Keys registered this way are static at the IdP. An SP that needs to rotate keys without involving the IdP administrator uses `jwks_uri` or a Client ID Metadata Document instead.

## Fetching Client Metadata

Retrieval of Client ID Metadata Documents and `jwks_uri` documents is subject to the server-side request forgery considerations of {{I-D.ietf-oauth-client-id-metadata-document}}. The origin binding of {{request-validation}} limits such requests to the host the IdP already redirects users to.

## Name Identifier Disclosure

`sub_id` discloses to the Migrated Client a name identifier that the same party already receives over SAML, so migration reveals nothing new. The restriction in {{continuity}} on which clients receive it keeps pairwise identifiers pairwise. Once all accounts are linked, the SP no longer needs the claim and the IdP MAY let the administrator stop sending it.

Linking by `nameid` inherits the properties of the identifier: if the SAML connection used a reassignable identifier such as an email address, so does the link. SPs SHOULD perform the link once per account and rely on `iss` and `sub` afterwards.

## Downgrade {#downgrade}

While both connections exist, the SP accepts whichever is active. An SP MUST NOT accept SAML assertions for a connection whose active protocol is OpenID Connect, so that completing a migration actually retires the SAML attack surface at the SP.

During a staged cutover ({{staged}}) neither protocol is yet the only active one, and the SP accepts both for the connection. The SAML attack surface therefore remains for as long as the stage lasts. The IdP selects which users sign in with OpenID Connect, so the SP does not know which users have been moved and accepts either protocol until the cutover is completed, at which point the rule above applies. An SP that does know, because it selects the protocol for some users itself, SHOULD NOT accept a SAML assertion for a user it has moved to OpenID Connect.

## Third Party Initiated Login {#sec-third-party-login}

Anyone can send a user's browser to the SP's login initiation endpoint ({{third-party-login}}), so a request there carries no authority. Its only effect is to make the SP start a sign-in, and the SP starts one only at an issuer it already holds a connection to for that endpoint, whose administrator has enabled it. An `iss` naming any other issuer is refused, which prevents the endpoint from being used to send users to an attacker's OpenID Provider. The outcome is an ordinary authentication response, validated in the ordinary way.

As with any sign-in the user did not start at the SP, an attacker can cause a victim's browser to begin one. This is the same exposure as an unsolicited SAML response, which the connection being replaced typically already accepted. The restriction on `target_link_uri` prevents the endpoint from being used as an open redirector.

# IANA Considerations

## OAuth Authorization Server Metadata

This section registers the following in the "OAuth Authorization Server Metadata" registry {{IANA.oauth-parameters}}:

* Metadata Name: `saml_migration_request_endpoint`
* Metadata Description: URL to which a SAML connection migration request is sent
* Change Controller: IETF
* Specification Document: {{op-metadata}}

* Metadata Name: `saml_migration_endpoint`
* Metadata Description: URL of the SAML connection migration endpoint, to which the user agent is sent
* Change Controller: IETF
* Specification Document: {{op-metadata}}

* Metadata Name: `saml_migration_token_endpoint`
* Metadata Description: URL at which a SAML connection migration code is redeemed
* Change Controller: IETF
* Specification Document: {{op-metadata}}

* Metadata Name: `saml_idp_entity_id`
* Metadata Description: SAML entity ID of the identity provider operated by the issuer, when it uses a single one
* Change Controller: IETF
* Specification Document: {{op-metadata}}

* Metadata Name: `saml_migration_deferred_supported`
* Metadata Description: Whether a migration request can be held for an administrator's approval
* Change Controller: IETF
* Specification Document: {{op-metadata}}

* Metadata Name: `saml_migration_client_id_metadata_document_supported`
* Metadata Description: Whether Client ID Metadata Documents are accepted in migration requests
* Change Controller: IETF
* Specification Document: {{op-metadata}}

## OAuth Dynamic Client Registration Metadata

* Client Metadata Name: `saml_sp_entity_id`
* Client Metadata Description: SAML entity ID of the service provider this client replaces
* Change Controller: IETF
* Specification Document: {{by-reference}}

## JSON Web Token Claims

This section registers the following in the "JSON Web Token Claims" registry {{IANA.jwt}}:

* Claim Name: `saml_idp_entity_id`
* Claim Description: SAML entity ID of the identity provider in a SAML connection
* Change Controller: IETF
* Specification Document(s): {{response}}

* Claim Name: `saml_sp_entity_id`
* Claim Description: SAML entity ID of the service provider in a SAML connection
* Change Controller: IETF
* Specification Document(s): {{response}}

## Media Type

This section registers `application/saml-migration-response+jwt` in the "Media Types" registry {{IANA.media-types}} in the manner described in {{RFC6838}}, for use as the `typ` of a migration response.

## XML Namespace

* URI: `urn:ietf:params:xml:ns:saml-connection-migration`
* Registrant Contact: IETF
* XML: None. Namespace URIs do not represent an XML specification.

--- back

# Open Questions

* Whether client secrets should be supported at all, given that the SP can always register a key.
* Whether the code redemption request of a client described by value should carry proof of possession of the registered key, for example a client assertion signed with it, as that of a client described by reference does.
* Whether a client described by value with a `jwks_uri` should authenticate the migration request as well, and what identifier its assertion would carry before a `client_id` has been assigned.
* Whether clients described by reference, which have nothing to register or receive when redeeming the code, could receive the signed response directly in the redirect.
* Whether the migration request should be form-encoded, as a pushed authorization request is, rather than JSON.
* Whether signed migration requests should be defined here for SPs that have a SAML signing key.
* Whether `sub_id` should be released only on request, for example through a scope, rather than always sent to Migrated Clients, and how an IdP associates a Resource Authorization Server audience with a Migrated Client so that it can be included in ID-JAGs.
* Which document registers the `saml-nameid` Subject Identifier Format, and whether its definition will permit reassignable formats such as email addresses, which {{continuity}} depends on for the most common SAML connections.
* Whether the origin rule should be tightened for path-based multi-tenant service providers.
* SCIM: a provisioning connection configured alongside SAML is unaffected, but its `externalId` relationship to `sub` could be stated.
* Whether deferred approval should depend normatively on {{I-D.ietf-oauth-deferred-token-response}} once it is stable, and whether the IdP should notify the SP of a decision at a callback endpoint, as that specification allows, in addition to polling.
* Whether a deferred request should be offered to an administrator for approval before its code has been redeemed when the client's keys come from the SP's origin.
* Whether the IdP should be required to send `login_hint` when it starts a sign-in ({{third-party-login}}), so that the SP can tell when the user who arrives is not the one already signed in.
* Whether a validated migration response could also establish a management channel between the two parties, for example by letting the IdP authenticate later configuration requests with the SAML signing key, so that a migrated connection can then be maintained by a protocol such as {{FEDSETUP-CONFIG}}.

# Acknowledgments
{:numbered="false"}

TODO
