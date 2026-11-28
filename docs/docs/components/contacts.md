---
sidebar_position: 95
---

# Contacts

_Where this fits: this page covers deployment. How to use it: [Contacts](../user-guide/contacts.md)._

MijnBureau supplies an installation of [Contacts](https://github.com/suitenumerique/contacts),
the shared address book from LaSuite. It stores personal and organisation-wide contacts,
groups and labels, and serves the people and group suggestions that Docs, Drive, Messages and
Calendars show while sharing or addressing mail.

## Availability

Contacts is **disabled by default** (`application.contacts.enabled: false`). The upstream
project (`suitenumerique/contacts`) only publishes mutable `main` image tags in a private GHCR
package at the moment, so enabling Contacts requires a public image source. The `demo`
environment uses the public images that MinBZK builds from its fork:

```yaml
container:
  contacts_backend:
    repository: "minbzk/contacts-backend"
    tag: "main"
  contacts_frontend:
    repository: "minbzk/contacts-frontend"
    tag: "main"
```

The `ghcr.io/minbzk/contacts-*` packages are public and multi-arch (amd64/arm64). `main` is
mutable, so a rollout picks up a newer image when the pods restart. Other installs can either
point `container.contacts_*` at their own build, or keep the upstream defaults and add a GHCR
image pull secret for the private packages.

## Configuration

To configure this solution, you can override the default settings for your environment. The
defaults are located in the folder `helmfile/environments/default`.

| Name                                      | Description                                            |
| ----------------------------------------- | ------------------------------------------------------ |
| `global.domain`                           | The domain name of your MijnBureau instance            |
| `global.hostname.contacts`                | The subdomain of the Contacts frontend and API         |
| `application.contacts.enabled`            | Enable Contacts                                        |
| `application.contacts.namespace`          | The Kubernetes namespace name                          |
| `application.contacts.secretKey`          | Django secret key                                      |
| `application.contacts.saltKey`            | Salt used to encrypt sensitive fields                  |
| `application.contacts.phoneDefaultRegion` | Region applied to phone numbers without a country code |
| `application.contacts.adminIpAllowlist`   | Client CIDRs allowed on the Django admin URL           |
| `authentication.client.contacts.*`        | OIDC client credentials                                |
| `database.contacts.*`                     | PostgreSQL connection details                          |
| `cache.contacts.*`                        | Valkey connection details                              |
| `pvc.contacts.*`                          | Storage requirements for PostgreSQL and Valkey         |
| `resource.contacts.*`                     | Resources for each component                           |
| `container.contacts_*`                    | Container image selection                              |

The UI language follows `global.defaultLocale` (`nl-nl` for `nl`, `en-us`
otherwise) and phone numbers without a country code are parsed for
`application.contacts.phoneDefaultRegion` (default `NL`).

With Messages enabled, "Send a message" on a contact card opens the Messages
inbox instead of the OS mail client (`FRONTEND_MESSAGES_COMPOSE_URL`).
Messages has no per-recipient compose URL yet, so the address is not
prefilled.

## Components

| Component | Description                                                    |
| --------- | -------------------------------------------------------------- |
| Backend   | Django API and admin                                           |
| Worker    | Dramatiq worker for imports, trash purge and CardDAV changes   |
| Frontend  | Caddy serving the single-page application and proxying the API |

Contacts needs PostgreSQL and Valkey. Unlike the other LaSuite applications it keeps contact
photos inline and serves its static assets from the image, so it does not use the object
store.

## Relation to identity

Users authenticate through Keycloak; Contacts is not an identity provider. It stores address
book data around the Keycloak accounts and uses the configured OIDC claim to resolve
organisations.

Entitlements use the local backend (`ENTITLEMENTS_BACKEND`): every authenticated user may use
the app, and nobody is an organisation admin. MijnBureau does not run DeployCenter, the only
other backend upstream supports.

## Administration

The Django admin is not publicly routed, matching the other LaSuite applications: the frontend
proxy answers `403` for `/admin` to every client outside
`application.contacts.adminIpAllowlist` (default: loopback only). Break-glass access is a
`kubectl port-forward` to the backend service, see
[Application administration](../operating/application-admin.md#lasuite-applications-django-admin).
Setting the allowlist to `"0.0.0.0/0 ::/0"` publishes the admin on the application host again.

## More information

- [Upstream repository](https://github.com/suitenumerique/contacts)
- [Multi-tenancy and organisations](../security/multi-tenancy.md)
