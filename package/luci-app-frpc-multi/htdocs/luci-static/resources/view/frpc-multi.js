'use strict';
'require view';
'require form';
'require uci';
'require rpc';
'require ui';
'require dom';
'require poll';

var config = 'frpc-multi';
var validID = /^[A-Za-z][A-Za-z0-9_]{0,63}$/;
var callStatus = rpc.declare({ object: config, method: 'status', params: [], expect: { '': {} }, reject: true });
var callApply = rpc.declare({ object: config, method: 'apply', params: [], expect: { '': {} }, reject: true });
var callAction = rpc.declare({ object: config, method: 'action', params: ['server_id', 'action'], expect: { '': {} }, reject: true });
// LuCI 18f3914: Map.save() parses then calls uci.save(); uci.apply() is global.
// Commit only this package after Map.save() has resolved.
var callCommit = rpc.declare({ object: 'uci', method: 'commit', params: ['config'], reject: true });

var connectionText = { disabled: _('Disabled'), stopped: _('Stopped'), unknown: _('Connection state unknown'),
	connecting: _('Connecting'), online: _('Logged in'), reconnecting: _('Reconnecting'), error: _('Connection failed') };
var connectionErrors = {
	observer_not_started: _('Status collection is not enabled yet; restart this connection to enable it'), collector_unavailable: _('Status collector unavailable'),
	observation_missing: _('Waiting for client status evidence'), observation_invalid: _('Invalid status record'),
	observation_mismatch: _('Status record does not match the current process'), observation_stale: _('Status evidence has expired'),
	unknown_event: _('Incomplete status event; waiting for confirmation'), connect_failed: _('Connection or login failed'),
	auth_rejected: _('Server rejected authentication'), login_rejected: _('Server rejected login'),
	control_init_failed: _('Control connection initialization failed'), control_closed: _('Control connection closed'),
	heartbeat_timeout: _('Server heartbeat timed out'), heartbeat_rejected: _('Server rejected heartbeat')
};
var applyText = { synced: _('Synchronized'), pending: _('Configuration not applied'), rollback: _('Rolled back'), error: _('Apply error') };
var errorText = {
	busy: _('Service busy; please try again later'), validation_failed: _('Configuration validation failed'),
	invalid_config: _('Invalid configuration'), verify_failed: _('frpc configuration validation failed'),
	invalid_id: _('Invalid stable ID'), invalid_action: _('Unsupported action'),
	missing_server: _('Parent connection does not exist'), disabled: _('Connection or global switch disabled'),
	not_found: _('Connection does not exist'), start_failed: _('Process failed to start'),
	stop_failed: _('Process failed to stop'), rollback_failed: _('Rollback failed'),
	write_failed: _('Failed to write configuration'), config_changed: _('Configuration changed; please apply again'),
	invalid_argument: _('Invalid action parameters'), internal_error: _('Internal service error'), exec_failed: _('Failed to execute service entry point'),
	unknown_server: _('Connection does not exist'), config_read_failed: _('Failed to read committed configuration'),
	service_unavailable: _('Unable to read process manager status'), runtime_unavailable: _('Runtime directory or dependencies unavailable'),
	candidate_write_failed: _('Failed to write candidate configuration'), state_write_failed: _('Failed to write status record'),
	runtime_write_failed: _('Failed to write runtime configuration'), apply_interrupted: _('Previous apply did not complete'),
	startup_failed: _('Process failed to start'), apply_failed: _('Some connections failed to apply; check the overview'),
	expected_string: _('Required text is empty or incorrectly formatted'), expected_port: _('Port must be between 1 and 65535'),
	duplicate_name: _('Duplicate name within the same connection'), domain_required: _('Enter at least one domain or subdomain'),
	wss_requires_tls: _('WSS requires TLS'), invalid_cert_path: _('Invalid CA path'),
	tls_options_disabled: _('Certificate options cannot be retained when TLS is disabled'),
	inapplicable_option: _('Some fields do not apply to the current type'),
	listener_conflict: _('Visitor listener conflict'), invalid_domain: _('Invalid domain'),
	invalid_host: _('Invalid address'), expected_ip_literal: _('Listen address must be an IP address'),
	unknown_option: _('Unsupported configuration field'),
	invalid_plugin_type: _('Unsupported client plugin'), plugin_requires_stream_proxy: _('Plugins only support TCP or STCP proxies'),
	plugin_credential_too_long: _('SOCKS5 username and password must each be at most 255 UTF-8 bytes'),
	invalid_plugin_username: _('HTTP proxy username must not contain a colon'),
	expected_integer: _('Enter an integer within the allowed range'), invalid_value: _('Invalid option value'),
	invalid_map_key: _('Invalid key in key=value list'), duplicate_value: _('Duplicate items or keys in list'),
	invalid_bandwidth: _('Bandwidth limit must be a non-negative number followed by KB or MB, such as 1MB; 0 means unlimited'),
	invalid_url: _('Invalid URL format or scheme'), invalid_path: _('Path must start with /'),
	annotations_too_large: _('Total annotation size exceeds the allowed limit'),
	certificate_pair_required: _('TLS client certificate and private key must be provided together'),
	heartbeat_timeout_too_short: _('Heartbeat timeout must not be less than the heartbeat interval'),
	group_required: _('A load balancing group name is required when a group key is specified'),
	http_auth_pair_required: _('HTTP username and password must be provided together'),
	invalid_http_user: _('HTTP Basic authentication or routing username must not contain a colon'),
	health_check_plugin_conflict: _('Client plugins cannot use local backend health checks'),
	health_check_type_required: _('Select a health check type first'),
	health_check_path_required: _('HTTP health checks require a path starting with /'),
	expected_boolean: _('Boolean options must be enabled or disabled'), expected_list: _('This field must use a UCI list'),
	empty_list: _('List must not be empty'), control_character: _('Field contains disallowed control characters'),
	invalid_utf8: _('Field is not valid UTF-8 text')
};
var errorFields = ['sections', 'section', 'id', 'options', 'enabled', 'label', 'server_addr',
	'server_port', 'protocol', 'user', 'token', 'tls_enable', 'tls_trusted_ca_file',
	'tls_server_name', 'server', 'name', 'type', 'local_ip', 'local_port', 'remote_port',
	'custom_domains', 'subdomain', 'secret_key', 'allow_users', 'server_name', 'server_user',
	'bind_addr', 'bind_port', 'plugin_type', 'plugin_auth_enable', 'plugin_username', 'plugin_password'];

function safeError(code) {
	return typeof code == 'string' && Object.prototype.hasOwnProperty.call(errorText, code) ? errorText[code] : _('Operation failed (unknown error code)');
}

function responseError(reply) {
	var message = safeError(reply && reply.error);
	if (reply && Array.isArray(reply.errors)) {
		reply.errors.slice(0, 10).forEach(function(e) {
			if (e && Number.isInteger(e.section) && e.section >= 0 && errorFields.indexOf(e.field) >= 0)
				message = _('%s; configuration item #%s / %s: %s').format(message, e.section, e.field, safeError(e.code));
		});
	}
	return message;
}

function validPort(value) {
	return /^\d+$/.test(String(value)) && +value >= 1 && +value <= 65535;
}

function utf8Length(value) {
	try { return encodeURIComponent(value).replace(/%[A-F\d]{2}/gi, 'x').length; }
	catch (e) { return Infinity; }
}

function certPath(value) {
	return !value || (/^\/etc\/frpc-multi\/certs\/[A-Za-z0-9_./-]+$/.test(value) &&
		value.indexOf('..') < 0 && value.indexOf('//') < 0 && value.indexOf('/./') < 0 && !/\/(?:\.)?$/.test(value));
}

// Also check unedited grid rows: GridSection.parse() only parses editable cells.
function validateSnapshot() {
	var sections = uci.sections(config), servers = Object.create(null), names = Object.create(null);
	sections.forEach(function(s) {
		if (s['.anonymous'] || !validID.test(s['.name']))
			throw new Error(_('Configuration must use named section IDs starting with a letter and containing at most 64 characters.'));
		if (s['.type'] == 'server') servers[s['.name']] = true;
	});
	sections.forEach(function(s) {
		var kind = s['.type'];
		function required(field) {
			if (typeof s[field] != 'string' || !s[field].trim())
				throw new Error(_('Configuration item %s: please fill in %s (disabled items must also be complete).').format(s['.name'], field));
		}
		function port(field) {
			if (!validPort(s[field])) throw new Error(_('Configuration item %s: %s must be between 1 and 65535.').format(s['.name'], field));
		}
		if (kind == 'server') {
			required('server_addr'); port('server_port');
			if (s.protocol == 'wss' && s.tls_enable == '0') throw new Error(_('WSS requires TLS.'));
			['tls_trusted_ca_file', 'tls_cert_file', 'tls_key_file', 'oidc_trusted_ca_file'].forEach(function(field) {
				if (!certPath(s[field])) throw new Error(_('Certificate files must be under /etc/frpc-multi/certs/ and must not contain path traversal.'));
			});
			if (!!s.tls_cert_file != !!s.tls_key_file) throw new Error(_('TLS client certificate and private key must be provided together.'));
			if (s.auth_method == 'oidc') {
				['oidc_client_id', 'oidc_client_secret', 'oidc_token_endpoint_url'].forEach(required);
				if (s.token != null) throw new Error(_('Token must not be retained in OIDC mode.'));
			}
		} else if (kind == 'proxy' || kind == 'visitor') {
			if (!servers[s.server]) throw new Error(_('Child items must reference an existing connection; save the connection before adding child items.'));
			required('name');
			var key = s.server + ':' + kind + ':' + s.name;
			if (names[key]) throw new Error(_('%s names must be unique within the same connection.').format(kind));
			names[key] = true;
			if (kind == 'proxy') {
				var plugin = s.plugin_type || 'none';
				if (['none', 'socks5', 'http_proxy'].indexOf(plugin) < 0) throw new Error(_('Select a supported client plugin.'));
				if (plugin == 'none') {
					port('local_port');
					if (s.plugin_auth_enable != null || s.plugin_username != null || s.plugin_password != null)
						throw new Error(_('Plugin authentication fields must not be retained when no plugin is used.'));
				} else {
					if (['tcp', 'stcp'].indexOf(s.type) < 0) throw new Error(_('Client plugins only support TCP or STCP proxies.'));
					if (s.local_ip != null || s.local_port != null) throw new Error(_('Local service address and port must not be retained in plugin mode.'));
					if (s.plugin_auth_enable != null && ['0', '1'].indexOf(s.plugin_auth_enable) < 0)
						throw new Error(_('Invalid plugin authentication switch.'));
					if (s.plugin_auth_enable == '0') {
						if (s.plugin_username != null || s.plugin_password != null) throw new Error(_('Credentials must not be retained when plugin authentication is disabled.'));
					} else {
						if (typeof s.plugin_username != 'string' || !s.plugin_username || typeof s.plugin_password != 'string' || !s.plugin_password)
							throw new Error(_('Username and password are required when plugin authentication is enabled (disabled items must also be complete).'));
						if (plugin == 'socks5' && (utf8Length(s.plugin_username) > 255 || utf8Length(s.plugin_password) > 255))
							throw new Error(_('SOCKS5 username and password must each be at most 255 UTF-8 bytes.'));
						if (plugin == 'http_proxy' && s.plugin_username.indexOf(':') >= 0)
							throw new Error(_('HTTP proxy username must not contain a colon.'));
					}
				}
				if (['tcp', 'udp', 'http', 'https', 'stcp', 'sudp'].indexOf(s.type) < 0) throw new Error(_('Select a supported proxy type.'));
				if (s.type == 'tcp' || s.type == 'udp') port('remote_port');
				if ((s.type == 'http' || s.type == 'https') && !(Array.isArray(s.custom_domains) && s.custom_domains.length) && !s.subdomain)
					throw new Error(_('HTTP/HTTPS requires at least one domain or subdomain.'));
			} else {
				if (['stcp', 'sudp'].indexOf(s.type) < 0) throw new Error(_('Select a supported visitor type.'));
				required('server_name'); port('bind_port');
			}
			if (s.type == 'stcp' || s.type == 'sudp') required('secret_key');
		}
	});
}

var StableGrid = form.GridSection.extend({
	renderSectionAdd: function() {
		return E([]);
	},
	renderContents: function() {
		var node = this.super('renderContents', arguments), heading = node.querySelector('h3');
		var header = E('div', { 'class': 'frpc-multi-section-header',
			'style': 'display:flex;align-items:center;justify-content:space-between;gap:1em;flex-wrap:wrap;margin-bottom:1em' });
		heading.parentNode.insertBefore(header, heading);
		heading.style.margin = '0';
		header.appendChild(heading);
		header.appendChild(E('button', { 'class': 'cbi-button cbi-button-add frpc-multi-add',
			'type': 'button', 'data-section-type': this.sectiontype, 'aria-label': _('Add %s').format(this.title),
			'disabled': this.map.readonly || null, 'click': ui.createHandlerFn(this, 'handleAdd') }, [_('Add')]));
		return node;
	},
	handleAdd: function() {
		if (this.map.readonly) return Promise.reject(new Error(_('Write permission denied.')));
		var self = this, kind = this.sectiontype, data = {};
		data[kind] = {};
		// Keep new entries local to the modal until all fields have validated.
		var m = new form.JSONMap(data), s = m.section(form.NamedSection, kind, kind);
		s.tabs = this.tabs; s.tab_names = this.tab_names;
		var name = s.option(form.Value, '_section_id', _('Name (stable ID)'));
		name.tab = 'basic';
		name.rmempty = false;
		name.description = _('Start with a letter, use only letters, digits and underscores, and at most 64 characters; fixed after saving and used by child references.');
		name.validate = function(sid, value) {
			return (validID.test(value || '') && !uci.get(config, value)) || _('Name is invalid or already exists.');
		};
		this.cloneOptions(this, s);
		return m.render().then(function(node) {
			ui.showModal(_('Add %s').format(self.title), [node, E('div', { 'class': 'right' }, [
				E('button', { 'class': 'cbi-button', 'click': ui.hideModal }, [_('Cancel')]), ' ',
				E('button', { 'class': 'cbi-button cbi-button-positive important',
					'click': ui.createHandlerFn(self, 'saveNewEntry', m) }, [_('Save')])
			])], 'cbi-modal');
		});
	},
	saveNewEntry: function(modalMap) {
		var self = this, added = false, name;
		// JSONMap writes only to memory; do not redraw its widgets before closing.
		modalMap.checkDepends();
		return modalMap.parse().then(function() {
			var values = modalMap.data.get(modalMap.config, self.sectiontype);
			name = values._section_id;
			if (self.map.readonly || !validID.test(name || '') || uci.get(config, name))
				throw new Error(_('Name is invalid, already exists, or write permission is denied.'));
			uci.add(config, self.sectiontype, name);
			added = true;
			Object.keys(values).forEach(function(key) {
				if (key.charAt(0) != '.' && key != '_section_id') uci.set(config, name, key, values[key]);
			});
			return uci.save();
		}).catch(function(error) {
			if (added) uci.remove(config, name);
			throw error;
		}).then(function() {
			ui.hideModal();
			return self.map.load().then(self.map.reset.bind(self.map));
		}).then(this.map.frpcMultiView.refreshDraft.bind(this.map.frpcMultiView));
	},
	addModalOptions: function(section, sid) {
		var name = section.option(form.Value, '_section_id', _('Name (stable ID)'));
		name.tab = 'basic';
		name.readonly = true;
		name.cfgvalue = function() { return sid; };
		name.write = name.remove = function() {};
		name.description = _('The stable ID of an existing item cannot be changed to avoid breaking child references.');
		section.children.unshift(section.children.pop());
	},
	handleRemove: function(sid, ev) {
		if (this.sectiontype == 'server' && uci.sections(config).some(function(s) {
			return (s['.type'] == 'proxy' || s['.type'] == 'visitor') && s.server == sid;
		})) {
			ui.addNotification(null, E('p', {}, [_('This connection still has proxies or visitors; remove all its child items (including disabled items) first.')]), 'error');
			return Promise.resolve();
		}
		return this.super('handleRemove', [sid, ev]).then(this.map.frpcMultiView.refreshDraft.bind(this.map.frpcMultiView));
	},
	handleModalSave: function() {
		return this.super('handleModalSave', arguments).then(this.map.frpcMultiView.refreshDraft.bind(this.map.frpcMultiView));
	}
});

function option(section, cls, name, title, required, modal) {
	var o = section.option(cls, name, title);
	o.rmempty = !required;
	if (modal) o.modalonly = true;
	return o;
}

function enable(section) {
	var o = option(section, form.Flag, 'enabled', _('Enable'), true);
	o.default = '1';
	return o;
}

function portOption(section, name, title, modal) {
	var o = option(section, form.Value, name, title, true, modal);
	o.datatype = 'and(port,min(1))';
	return o;
}

function secretOption(section, name, title) {
	var o = option(section, form.Value, name, title, name == 'secret_key', true);
	o.password = true;
	o.description = _('Masking only hides the on-screen value; secrets in UCI and runtime configuration are not encrypted at rest.');
	return o;
}

function childOptions(section) {
	enable(section);
	var o = option(section, form.ListValue, 'server', _('Parent connection (stable ID)'), true);
	o.load = function(sid) {
		this.keylist = []; this.vallist = [];
		uci.sections(config, 'server').forEach(function(s) {
			this.value(s['.name'], E('span', {}, [(s.label || s['.name']) + ' [' + s['.name'] + ']']));
		}, this);
		return this.map.data.get(this.map.config, sid, 'server');
	};
	o.validate = function(sid, value) {
		return (validID.test(value || '') && uci.get(config, value, '.type') == 'server') || _('Select an existing connection.');
	};
	o = option(section, form.Value, 'name', _('FRP name'), true);
	o.validate = function(sid, value) {
		return (typeof value == 'string' && value.trim().length > 0) || _('Name must not be empty.');
	};
}

function pluginDepends(option, authenticated) {
	['tcp', 'stcp'].forEach(function(type) {
		['socks5', 'http_proxy'].forEach(function(plugin) {
			var depends = { type: type, plugin_type: plugin };
			if (authenticated) depends.plugin_auth_enable = '1';
			option.depends(depends);
		});
	});
	option.retain = false;
}

function localServiceDepends(option) {
	['tcp', 'stcp'].forEach(function(type) { option.depends({ type: type, plugin_type: 'none' }); });
	['udp', 'http', 'https', 'sudp'].forEach(function(type) { option.depends('type', type); });
	option.retain = false;
}

// Optional booleans use three states so merely editing a row does not pin
// upstream defaults. All advanced options remain modal-only.
function advancedOption(section, name, title, kind, choices, description) {
	var cls = kind == 'list' || kind == 'pairs' ? form.DynamicList :
		kind == 'bool' || choices ? form.ListValue : form.Value;
	var o = option(section, cls, name, title, false, true);
	o.tab = 'advanced';
	o.description = description || '';
	if (kind == 'bool' || choices) {
		o.value('', _('Default (not written to configuration)'));
		(kind == 'bool' ? [['1', _('Enable')], ['0', _('Disable')]] : choices).forEach(function(v) {
			o.value(Array.isArray(v) ? v[0] : v, Array.isArray(v) ? v[1] : v);
		});
	}
	if (kind == 'secret') o.password = true;
	if (kind == 'uint') o.datatype = 'and(uinteger,range(0,2147483647))';
	if (kind == 'positive') o.datatype = 'and(uinteger,range(1,2147483647))';
	if (kind == 'ip') o.datatype = 'ipaddr("nomask")';
	if (kind == 'cert') {
		o.placeholder = '/etc/frpc-multi/certs/';
		o.validate = function(sid, value) { return certPath(value) || _('Only files under /etc/frpc-multi/certs/ are allowed; path traversal is not permitted.'); };
	}
	if (kind == 'pairs') {
		o.description = _('%s Each item is key=value, separated at the first equals sign; keys must be unique.').format(o.description);
		o.validate = function(sid, value) {
			if (!value) return true;
			var items = Array.isArray(value) ? value : [value], seen = Object.create(null);
			for (var i = 0; i < items.length; i++) {
				var at = items[i].indexOf('='), key = items[i].slice(0, at);
				var header = /^(?:health_check_http_headers|request_headers_set|response_headers_set)$/.test(name);
				var identity = header ? key.toLowerCase() : key;
				var validKey = header ? /^[!#$%&'*+.^_`|~0-9A-Za-z-]+$/.test(key) : /^[A-Za-z0-9_][A-Za-z0-9_./-]*$/.test(key);
				if (at <= 0 || !validKey || key.length > 253 || /[\x00-\x1f\x7f]/.test(items[i]) || seen[identity])
					return _('Enter valid key=value items with unique keys.');
				seen[identity] = true;
			}
			return true;
		};
		// DynamicList validates individual input items; validate the full array
		// before parse() can write same-key, different-value entries to UCI.
		o.parse = function(sid) {
			if (this.isActive(sid) && this.validate(sid, this.formvalue(sid)) !== true)
				return Promise.reject(new Error(_('Key-value list contains invalid items or duplicate keys.')));
			return form.DynamicList.prototype.parse.apply(this, arguments);
		};
	}
	if (errorFields.indexOf(name) < 0) errorFields.push(name);
	return o;
}

function advancedTabs(section) {
	section.tab('basic', _('Basic'));
	section.tab('advanced', _('Advanced'), _('For frpc 0.66.0. Leave empty to use existing defaults; changing type or authentication method clears inapplicable fields. Secrets and credentials in headers are stored in plain text; configure with care.'));
	section.children.forEach(function(o) { if (!o.tab) o.tab = 'basic'; });
}

function serverAdvanced(section) {
	var o = option(section, form.ListValue, 'auth_method', _('Authentication method'), true, true);
	o.tab = 'advanced'; o.value('token', 'Token'); o.value('oidc', 'OIDC');
	if (errorFields.indexOf('auth_method') < 0) errorFields.push('auth_method');
	o.default = 'token';
	advancedOption(section, 'auth_additional_scopes', _('Additional authentication scopes'), 'list').validate = function(sid, value) {
		return !value || (Array.isArray(value) ? value : [value]).every(function(v) {
			return v == 'HeartBeats' || v == 'NewWorkConns';
		}) || _('Only HeartBeats and NewWorkConns are supported.');
	};
	[
		['oidc_client_id', _('OIDC Client ID')], ['oidc_client_secret', _('OIDC Client Secret'), 'secret'],
		['oidc_audience', _('OIDC Audience')], ['oidc_scope', _('OIDC Scope')],
		['oidc_token_endpoint_url', _('OIDC Token Endpoint URL')],
		['oidc_additional_endpoint_params', _('OIDC additional endpoint parameters'), 'pairs'],
		['oidc_trusted_ca_file', _('OIDC trusted CA file'), 'cert'],
		['oidc_insecure_skip_verify', _('Skip OIDC certificate verification (dangerous)'), 'bool']
	].forEach(function(f) {
		var option = advancedOption(section, f[0], f[1], f[2]);
		option.depends('auth_method', 'oidc');
		if (['oidc_client_id', 'oidc_client_secret', 'oidc_token_endpoint_url'].indexOf(f[0]) >= 0) option.rmempty = false;
	});
	section.getOption('oidc_insecure_skip_verify').description = _('Enabling this prevents verification of the OIDC endpoint identity; the Client Secret and tokens may be stolen. Use the default or disable this in production and configure the correct CA.');
	section.getOption('oidc_token_endpoint_url').description = _('OAuth2 Client Credentials endpoint; HTTPS is recommended. HTTP transmits the Client Secret and tokens in plain text and must not be used over untrusted networks.');
	section.getOption('token').depends('auth_method', 'token');
	[
		['tls_cert_file', _('TLS client certificate'), 'cert'], ['tls_key_file', _('TLS client private key'), 'cert'],
		['tls_disable_custom_first_byte', _('Disable TLS custom first byte'), 'bool']
	].forEach(function(f) { advancedOption(section, f[0], f[1], f[2]).depends('tls_enable', '1'); });
	[
		['transport_proxy_url', _('Upstream proxy URL for connecting to frps'), null, _('Only http://, socks5:// and ntlm:// are supported. Specify an explicit port with no path or query; the URL may contain credentials.')],
		['transport_dial_server_timeout', _('Server connection timeout (seconds)'), 'positive'],
		['transport_dial_server_keepalive', _('Server connection TCP keepalive (seconds)')],
		['transport_connect_server_local_ip', _('Local IP to bind when connecting to the server'), 'ip'],
		['transport_pool_count', _('Pre-established connection pool size'), 'uint'],
		['transport_tcp_mux', _('TCP multiplexing'), 'bool'],
		['transport_tcp_mux_keepalive_interval', _('Multiplexer keepalive interval (seconds)'), 'positive'],
		['transport_heartbeat_interval', _('Heartbeat interval (seconds)')],
		['transport_heartbeat_timeout', _('Heartbeat timeout (seconds)')],
		['udp_packet_size', _('UDP packet size'), 'positive'], ['dns_server', _('Custom DNS server')],
		['nat_hole_stun_server', _('NAT traversal STUN server')],
		['log_disable_print_color', _('Disable log colors'), 'bool'], ['metadatas', _('Connection metadata'), 'pairs']
	].forEach(function(f) { advancedOption(section, f[0], f[1], f[2], null, f[3]); });
	advancedOption(section, 'log_level', _('Log level'), null, ['trace', 'debug', 'info', 'warn', 'error'],
		_('Trace/Debug may log payloads or network information. Logs remain under service control; arbitrary log paths and raw log browsing are not available.'));
	['log_level', 'log_disable_print_color'].forEach(function(name) {
		section.getOption(name).readonly = true;
		section.getOption(name).description = _('The running service uses Debug with colors disabled for connection status collection; saved values are retained only for normal configuration generation. Raw logs are not written to disk or returned.');
	});
	['log_level', 'log_disable_print_color'].forEach(function(name) {
		var option = section.getOption(name);
		option.readonly = true;
		option.description = _('Structured status collection forces debug logging with colors disabled, overriding normal configuration values; this option is read-only. Raw logs and arbitrary log paths are not available.');
	});
	['transport_dial_server_keepalive', 'transport_heartbeat_interval', 'transport_heartbeat_timeout'].forEach(function(name) {
		section.getOption(name).validate = function(sid, value) {
			return !value || (/^-?\d+$/.test(value) && +value >= -1 && +value <= 2147483647) || _('Enter an integer from -1 to 2147483647; -1 disables the corresponding mechanism.');
		};
	});
	section.getOption('transport_proxy_url').password = true;
	section.getOption('udp_packet_size').datatype = 'and(uinteger,range(1,65507))';
	section.getOption('transport_tcp_mux_keepalive_interval').depends({transport_tcp_mux: '0', '!reverse': true});
}

function proxyAdvanced(section) {
	advancedOption(section, 'use_encryption', _('Encrypt proxy data'), 'bool');
	advancedOption(section, 'use_compression', _('Compress proxy data'), 'bool');
	var o = advancedOption(section, 'bandwidth_limit', _('Bandwidth limit'), null, null, _('For example, 500KB or 1MB; 0KB / 0MB means unlimited.'));
	o.validate = function(sid, value) {
		if (!value) return true;
		var match = /^(\d+(?:\.\d+)?)(KB|MB)$/.exec(value), number = match && +match[1];
		var bytes = match && number * (match[2] == 'KB' ? 1024 : 1048576);
		return !!match && bytes <= 2147483647 && (number === 0 || bytes >= 1) || _('Enter a non-negative number followed by KB or MB, between 1 and 2147483647 bytes; 0 means unlimited.');
	};
	advancedOption(section, 'bandwidth_limit_mode', _('Bandwidth limit enforcement side'), null, ['client', 'server']);
	o = advancedOption(section, 'proxy_protocol_version', _('Send PROXY Protocol to the backend'), null, ['v1', 'v2'], _('The backend must support the selected protocol or connections may fail.'));
	['tcp', 'http', 'https', 'stcp'].forEach(function(type) { o.depends('type', type); });
	['load_balancer_group', 'load_balancer_group_key'].forEach(function(name) {
		var option = advancedOption(section, name, name == 'load_balancer_group' ? _('Load balancing group') : _('Load balancing group key'), name == 'load_balancer_group_key' ? 'secret' : null);
		['tcp', 'http', 'https'].forEach(function(type) { option.depends('type', type); });
	});
	o = advancedOption(section, 'health_check_type', _('Health check type'), null, ['tcp', 'http']);
	['tcp', 'stcp'].forEach(function(type) { o.depends({type: type, plugin_type: 'none'}); });
	['http', 'https'].forEach(function(type) { o.depends('type', type); });
	[
		['health_check_timeout_seconds', _('Health check timeout (seconds)')],
		['health_check_max_failed', _('Health check maximum failures')],
		['health_check_interval_seconds', _('Health check interval (seconds)')]
	].forEach(function(f) {
		var option = advancedOption(section, f[0], f[1], 'positive');
		option.depends('health_check_type', 'tcp'); option.depends('health_check_type', 'http');
	});
	section.getOption('health_check_max_failed').description = _('The failure count in frpc 0.66.0 is cumulative and must not be treated as strictly consecutive failures. Failed checks unregister the proxy; it is registered again after recovery.');
	o = advancedOption(section, 'health_check_url', _('Health check HTTP path'), null, null, _('For example, /health; not a full URL. The target uses the local service address and port.'));
	o.rmempty = false;
	o.depends('health_check_type', 'http');
	o.validate = function(sid, value) { return typeof value == 'string' && /^\/[^\r\n]*$/.test(value) || _('Health check path must start with / and must not contain newlines.'); };
	advancedOption(section, 'health_check_http_headers', _('Health check HTTP headers'), 'pairs').depends('health_check_type', 'http');
	[
		['locations', _('HTTP route paths'), 'list'], ['http_user', _('HTTP Basic username')],
		['http_password', _('HTTP Basic password'), 'secret'], ['host_header_rewrite', _('Rewrite Host')],
		['request_headers_set', _('Set request headers'), 'pairs'],
		['response_headers_set', _('Set response headers'), 'pairs'],
		['route_by_http_user', _('Route by HTTP Basic user')]
	].forEach(function(f) { advancedOption(section, f[0], f[1], f[2]).depends('type', 'http'); });
	['http_user', 'route_by_http_user'].forEach(function(name) {
		section.getOption(name).validate = function(sid, value) { return !value || value.indexOf(':') < 0 || _('HTTP Basic authentication or routing username must not contain a colon.'); };
	});
	advancedOption(section, 'metadatas', _('Proxy metadata'), 'pairs');
	advancedOption(section, 'annotations', _('Proxy annotations'), 'pairs');
}

return view.extend({
	load: function() {
		return Promise.all([uci.load(config), callStatus().catch(function() { return null; }), uci.changes()]);
	},

	render: function(data) {
		var self = this;
		var m = this.map = new form.Map(config, _('FRP Multi-Connection'),
			_('Multiple connections run simultaneously, each with independent proxies and visitors. All configuration (including disabled items) must be complete and pass final backend validation. Save a connection before creating its child items. New IDs must start with a letter, contain only letters, digits and underscores, and be at most 64 characters long; changing the display name does not change the ID.'));
		m.frpcMultiView = this;
		var globals = uci.sections(config, 'global');
		if (globals.length != 1 || !validID.test(globals[0]['.name']) || globals[0]['.anonymous'])
			throw new Error(_('Exactly one named global section is required; check the frpc-multi configuration.'));
		var s = m.section(form.NamedSection, globals[0]['.name'], 'global', _('Global settings'));
		enable(s).title = _('Enable multi-connection service');
		s = m.section(StableGrid, 'server', _('Server connections'));
		s.addremove = true; s.anonymous = false; s.nodescriptions = true;
		enable(s);
		option(s, form.Value, 'label', _('Display name'));
		var o = option(s, form.Value, 'server_addr', _('Server address'), true);
		o.datatype = 'host'; o.description = _('Enter an IP address or domain without a protocol prefix or path.');
		portOption(s, 'server_port', _('Server port'));
		o = option(s, form.ListValue, 'protocol', _('Connection transport'), true);
		o.default = 'tcp';
		o.value('tcp', 'TCP'); o.value('websocket', 'WS'); o.value('wss', 'WSS');
		option(s, form.Value, 'user', _('User'), false, true);
		secretOption(s, 'token', _('Token (optional)'));
		o = option(s, form.Flag, 'tls_enable', _('Enable TLS'), true, true); o.default = '1';
		o.description = _('TLS cannot be disabled for WSS. Enabling TLS does not imply certificate verification; server identity verification is not guaranteed without a trusted CA.');
		o.validate = function(sid, value) {
			return !(this.section.formvalue(sid, 'protocol') == 'wss' && value != '1') || _('WSS requires TLS.');
		};
		o = option(s, form.Value, 'tls_trusted_ca_file', _('Trusted CA file'), false, true);
		o.depends('tls_enable', '1'); o.retain = false;
		o.placeholder = '/etc/frpc-multi/certs/ca.pem';
		o.validate = function(sid, value) { return certPath(value) || _('Only files under /etc/frpc-multi/certs/ are allowed; path traversal is not permitted.'); };
		o = option(s, form.Value, 'tls_server_name', _('TLS verification name'), false, true);
		o.depends('tls_enable', '1'); o.retain = false; o.datatype = 'host';
		serverAdvanced(s);
		advancedTabs(s);

		s = m.section(StableGrid, 'proxy', _('Proxy (provide services)'), _('The parent connection is referenced by stable ID. Changing type removes fields that no longer apply when saving.'));
		s.addremove = true; s.anonymous = false; s.nodescriptions = true;
		childOptions(s);
		o = option(s, form.ListValue, 'type', _('Proxy type'), true); o.default = 'tcp';
		['tcp', 'udp', 'http', 'https', 'stcp', 'sudp'].forEach(function(t) { o.value(t, t.toUpperCase()); });
		o = option(s, form.ListValue, 'plugin_type', _('Client plugin'), true, true); o.default = 'none';
		o.value('none', _('No plugin (forward local service)')); o.value('socks5', _('SOCKS5 proxy')); o.value('http_proxy', _('HTTP forward proxy'));
		o.depends('type', 'tcp'); o.depends('type', 'stcp'); o.retain = false;
		o.description = _('Plugins run inside frpc; no separate local SOCKS/HTTP proxy is needed. Only TCP and STCP are supported; plugins and local service forwarding are mutually exclusive.');
		o = option(s, form.Flag, 'plugin_auth_enable', _('Enable plugin authentication'), true, true); o.default = '1'; pluginDepends(o);
		o.description = _('Username and password are required by default. SOCKS5/HTTP Basic client authentication is not encrypted; use STCP or a trusted network. Disabling authentication creates an anonymous proxy, which should not be exposed to the Internet; this page does not configure firewall access control.');
		o = option(s, form.Value, 'plugin_username', _('Plugin username'), true, true); pluginDepends(o, true);
		o.validate = function(sid, value) {
			if (!value) return _('Enter the plugin username.');
			var plugin = this.section.formvalue(sid, 'plugin_type');
			if (plugin == 'socks5' && utf8Length(value) > 255) return _('SOCKS5 username must be at most 255 UTF-8 bytes.');
			return !(plugin == 'http_proxy' && value.indexOf(':') >= 0) || _('HTTP proxy username must not contain a colon.');
		};
		o = secretOption(s, 'plugin_password', _('Plugin password')); o.rmempty = false; pluginDepends(o, true);
		o.validate = function(sid, value) {
			if (!value) return _('Enter the plugin password.');
			return !(this.section.formvalue(sid, 'plugin_type') == 'socks5' && utf8Length(value) > 255) || _('SOCKS5 password must be at most 255 UTF-8 bytes.');
		};
		o = option(s, form.Value, 'local_ip', _('Local service address'), true, true); o.default = '127.0.0.1'; o.datatype = 'host';
		localServiceDepends(o);
		o = portOption(s, 'local_port', _('Local service port'), true); localServiceDepends(o);
		o = portOption(s, 'remote_port', _('Remote port'), true); o.depends('type', 'tcp'); o.depends('type', 'udp');
		o = option(s, form.DynamicList, 'custom_domains', _('Custom domains'), false, true);
		o.datatype = 'hostname'; o.depends('type', 'http'); o.depends('type', 'https');
		o.description = _('HTTP/HTTPS requires at least one custom domain or subdomain.');
		o = option(s, form.Value, 'subdomain', _('Subdomain'), false, true);
		o.datatype = 'hostname'; o.depends('type', 'http'); o.depends('type', 'https');
		o.validate = function(sid, value) { return !value || value.indexOf('.') < 0 || _('Subdomain must be a single domain label.'); };
		o = secretOption(s, 'secret_key', _('Secret key')); o.depends('type', 'stcp'); o.depends('type', 'sudp');
		o = option(s, form.DynamicList, 'allow_users', _('Allowed users'), false, true);
		o.depends('type', 'stcp'); o.depends('type', 'sudp');
		proxyAdvanced(s);
		advancedTabs(s);

		s = m.section(StableGrid, 'visitor', _('Visitor (access services)'),
			_('Only listens on 127.0.0.1 by default. A LAN or wildcard address broadens access; check access control and firewall settings yourself. This interface does not automatically open ports.'));
		s.addremove = true; s.anonymous = false; s.nodescriptions = true;
		childOptions(s);
		o = option(s, form.ListValue, 'type', _('Visitor type'), true); o.default = 'stcp';
		o.value('stcp', 'STCP'); o.value('sudp', 'SUDP');
		option(s, form.Value, 'server_name', _('Remote proxy name'), true, true);
		option(s, form.Value, 'server_user', _('Remote user'), false, true);
		secretOption(s, 'secret_key', _('Secret key'));
		o = option(s, form.Value, 'bind_addr', _('Local listen address'), true, true); o.default = '127.0.0.1'; o.datatype = 'ipaddr';
		o.description = _('Warning: a non-loopback address may allow other devices to access remote services; secret key verification does not provide access control for the local listener.');
		portOption(s, 'bind_port', _('Local listen port'), true);
		advancedOption(s, 'use_encryption', _('Encrypt visitor data'), 'bool');
		advancedOption(s, 'use_compression', _('Compress visitor data'), 'bool');
		advancedTabs(s);

		this.pending = E('p', { 'class': 'alert-message warning', 'role': 'status' }, []);
		this.statusNode = E('div', { 'style': 'max-width:100%;overflow-x:auto' }, []);
		this.showPending(data[2] && data[2][config] && data[2][config].length > 0);
		return m.render().then(function(node) {
			self.renderStatus(data[1]);
			if (!self.statusPoll) {
				self.statusPoll = function() { return self.busy ? Promise.resolve() : self.refreshStatus(); };
				poll.add(self.statusPoll, 5);
			}
			return E('div', {}, [E('h2', {}, [_('Runtime overview')]),
				E('p', {}, [_('Refreshes every 5 seconds. Logged-in status is based on current client login/disconnection events and does not prove successful proxy or visitor forwarding; unknown is shown when collection is unavailable or evidence has expired. Temporary start/stop actions only affect committed configuration.')]),
				E('button', { 'class': 'cbi-button', 'click': ui.createHandlerFn(self, 'refreshStatus') }, [_('Refresh status')]),
				self.statusNode, self.pending,
				E('p', {}, [_('Save and edit dialogs only save uncommitted drafts without applying them. Use Save & Apply on this page: save the form, commit only frpc-multi, then apply the service. Do not use the global pending changes bar instead of this page.')]),
				E('div', { 'style': 'max-width:100%;overflow-x:auto' }, [node])]);
		});
	},

	showPending: function(pending) {
		dom.content(this.pending, [pending ? _('Uncommitted configuration exists and has not been applied. Use Save & Apply on this page.') : _('Uncommitted drafts and runtime synchronization are shown separately; the backend determines the synchronization state in the overview.')]);
	},

	refreshDraft: function() {
		return uci.changes().then(function(changes) {
			this.showPending(!!(changes[config] && changes[config].length));
		}.bind(this)).catch(function() {
			dom.content(this.pending, [_('Unable to read draft status; do not assume configuration has been committed or applied.')]);
		}.bind(this));
	},

	renderStatus: function(reply) {
		if (!reply || reply.error || !Array.isArray(reply.servers) || typeof reply.enabled != 'boolean') {
			dom.content(this.statusNode, [E('p', { 'class': 'alert-message warning' }, [reply && reply.error
				? _('Status unavailable; process and connection states cannot be determined. %s').format(safeError(reply.error))
				: _('Status unavailable; process and connection states cannot be determined.')])]);
			return;
		}
		var self = this;
		var rows = reply.servers.filter(function(s) { return s && validID.test(s.server_id || ''); }).map(function(s) {
			// Drafts supply display names only; process, connection and sync states use the backend's committed snapshot.
			var local = uci.get(config, s.server_id) || {};
			var actions = ['start', 'stop', 'restart'].map(function(action, i) {
				var title = [_('Temporary start'), _('Temporary stop'), _('Temporary restart')][i];
				return E('button', { 'class': 'cbi-button', 'disabled': (self.map && self.map.readonly) || null,
					'title': title, 'aria-label': title,
					'click': ui.createHandlerFn(self, 'runAction', s.server_id, action) }, [[_('Start'), _('Stop'), _('Restart')][i]]);
			});
			var process = s.process_running === true ? _('Running') : s.process_running === false ? _('Not running') : _('Unknown');
			if (s.process_running === true && Number.isInteger(s.pid) && s.pid > 0) process = _('%s (PID %s)').format(process, s.pid);
			var connection = s.connection_state;
			if (connection == 'online' && (s.process_running !== true || s.connection_evidence !== 'client_log')) connection = 'unknown';
			var connectionError = s.connection_error && Object.prototype.hasOwnProperty.call(connectionErrors, s.connection_error) ? connectionErrors[s.connection_error] : '';
			var cells = [local.label || s.server_id, s.server_id, process,
				Object.prototype.hasOwnProperty.call(connectionText, connection) ? connectionText[connection] : _('Connection state unknown'),
				Object.prototype.hasOwnProperty.call(applyText, s.apply_state) ? applyText[s.apply_state] : _('Synchronization state unknown'),
				Number.isInteger(s.proxy_count) && s.proxy_count >= 0 ? s.proxy_count : '?',
				Number.isInteger(s.visitor_count) && s.visitor_count >= 0 ? s.visitor_count : '?',
				s.last_error ? safeError(s.last_error) : connectionError || (s.connection_error ? _('Unknown status reason') : _('None'))];
			return E('tr', { 'class': 'tr' }, cells.map(function(value, i) {
				return E('td', { 'class': 'td', 'data-title': [_('Name'), _('Stable ID'), _('Process'), _('Connection'), _('Synchronization'), _('Proxy'), _('Visitor'), _('Error')][i] }, [String(value)]);
			}).concat([E('td', { 'class': 'td', 'data-title': _('Temporary actions') }, [
				E('div', { 'style': 'display:inline-flex;gap:0.25em;white-space:nowrap' }, actions)
			])]));
		});
		var table = E('table', { 'class': 'table' }, [E('tr', { 'class': 'tr table-titles' },
			[_('Name'), _('Stable ID'), _('Process'), _('Connection'), _('Synchronization'), _('Proxy'), _('Visitor'), _('Error'), _('Temporary actions')].map(function(title) { return E('th', { 'class': 'th' }, [title]); }))].concat(rows));
		dom.content(this.statusNode, [E('p', {}, [reply.enabled ? _('Committed global switch: enabled') : _('Committed global switch: disabled')]),
			rows.length ? table : E('p', {}, [_('No committed server connections yet.')])]);
	},

	refreshStatus: function() {
		return callStatus().then(this.renderStatus.bind(this)).catch(function() { this.renderStatus(null); }.bind(this));
	},

	runExclusive: function(fn) {
		// This only prevents duplicate page actions and new polls; the shared backend lock serializes sessions.
		if (this.busy) return Promise.reject(new Error(_('A page operation is still in progress; please try again later.')));
		if (this.map.readonly) return Promise.reject(new Error(_('Write permission denied.')));
		this.busy = true;
		return Promise.resolve().then(fn).finally(function() { this.busy = false; }.bind(this));
	},

	runAction: function(sid, action) {
		if (!validID.test(sid || '') || ['start', 'stop', 'restart'].indexOf(action) < 0) return Promise.reject(new Error(_('Invalid action.')));
		return this.runExclusive(function() {
			return callAction(sid, action).then(function(reply) {
				if (!reply || reply.ok !== true) throw new Error(responseError(reply));
			}).then(this.refreshStatus.bind(this));
		}.bind(this)).catch(function() {
			ui.addNotification(null, E('p', {}, [_('Temporary action failed; check configuration, permissions and service status.')]), 'error');
		});
	},

	saveDraft: function() {
		return this.map.save(validateSnapshot).then(function() {
			this.showPending(true);
		}.bind(this));
	},

	handleSave: function() {
		return this.runExclusive(this.saveDraft.bind(this));
	},

	handleSaveApply: function() {
		var self = this, committed = false, commitRequested = false, failure = _('Check the form, permissions and service status.');
		return this.runExclusive(function() {
			return self.saveDraft().then(function() {
				commitRequested = true;
				return callCommit(config);
			}).then(function(result) {
				if (result !== 0) throw new Error(_('Failed to commit frpc-multi; service apply was not called.'));
				committed = true;
				return callApply();
			}).then(function(reply) {
				if (!reply || reply.ok !== true) {
					failure = responseError(reply);
					throw new Error(failure);
				}
				ui.addNotification(null, E('p', {}, [_('Configuration committed and applied; connection success still requires trusted status evidence or actual forwarding verification.')]), 'info');
			}).finally(function() {
				if (!committed) return;
				// Reload committed values even if runtime apply fails; commit and apply are separate phases.
				uci.unload(config);
				return uci.load(config).then(function() { return self.map.render(); }).then(function() {
					self.showPending(false);
					return self.refreshStatus();
				});
			});
		}).catch(function(e) {
			if (commitRequested && !committed)
				dom.content(self.pending, [_('Commit result was not confirmed; reload the page to check draft and runtime status. This page did not call service apply.')]);
			ui.addNotification(null, E('p', {}, [committed
				? _('Configuration committed, but runtime application was not confirmed; the old configuration may still be in use or a rollback may have occurred. %s').format(failure)
				: _('Saving or committing was not confirmed; service apply was not called. %s').format(failure)]), 'error');
			throw e;
		});
	}
});
