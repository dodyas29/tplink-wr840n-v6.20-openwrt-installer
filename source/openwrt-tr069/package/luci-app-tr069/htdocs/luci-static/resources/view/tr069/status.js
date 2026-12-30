'use strict';
'require view';
'require form';
'require uci';
'require rpc';
'require fs';
'require ui';
'require dom';

var callServiceList = rpc.declare({
	object: 'service',
	method: 'list',
	params: [ 'name' ],
	expect: { '': {} }
});

var callTr069Status = rpc.declare({
	object: 'tr069',
	method: 'status',
	expect: {}
});

var callTr069Inform = rpc.declare({
	object: 'tr069',
	method: 'inform',
	params: [ 'event' ],
	expect: {}
});

var callReboot = rpc.declare({
	object: 'system',
	method: 'reboot',
	expect: { result: 0 }
});

function serviceRunning(svclist) {
	var svc = (svclist || {})['tr069'];
	var instances = (svc && svc.instances) || {};
	for (var name in instances) {
		if (instances[name] && instances[name].running)
			return instances[name];
	}
	return null;
}

function loadLogText() {
	return L.resolveDefault(fs.stat('/sbin/logread'), null).then(function(st1) {
		return L.resolveDefault(fs.stat('/usr/sbin/logread'), null).then(function(st2) {
			var logger = st1 ? st1.path : (st2 ? st2.path : null);
			if (!logger)
				return '';
			return L.resolveDefault(fs.exec_direct(logger, [ '-e', '^' ]), '');
		});
	}).catch(function() { return ''; });
}

function escapeHtml(s) {
	return String(s == null ? '' : s)
		.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function renderStatusTable(svclist, status, running) {
	var enable = uci.get('tr069', 'local', 'enable') === '1';
	var url = uci.get('tr069', 'acs', 'url') || '';
	var acsUser = uci.get('tr069', 'acs', 'username') || '';
	var interval = uci.get('tr069', 'acs', 'periodic_interval') || '300';
	var periodic = uci.get('tr069', 'acs', 'periodic_enable') === '1';
	var allowFw = uci.get('tr069', 'local', 'allow_firmware_upgrade') === '1';
	var keepCfg = uci.get('tr069', 'local', 'firmware_keep_config') !== '0';
	var mfr = uci.get('tr069', 'device', 'manufacturer') || 'OpenWrt';
	var product = uci.get('tr069', 'device', 'product_class') || '';
	var serial = uci.get('tr069', 'device', 'serial_number') || '';
	var sw = uci.get('tr069', 'device', 'software_version') || '';
	var port = uci.get('tr069', 'local', 'port') || '7547';
	var iface = uci.get('tr069', 'local', 'interface') || 'wan';

	var stateText = running
		? _('Running') + (status && status.pid ? ' (PID ' + status.pid + ', ' + (status.name || 'easycwmpd') + ' ' + (status.version || '') + ')' : '')
		: _('Stopped');
	var stateColor = running ? 'green' : 'red';

	var rows = [
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left', 'width': '30%' }, _('Service status')),
			E('td', { 'class': 'td left' }, [
				E('strong', { 'style': 'color:' + stateColor }, stateText),
				(!running && enable && !url) ? E('div', { 'class': 'alert-message warning' }, _('TR-069 is enabled but the ACS URL is empty.')) : ''
			])
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Configuration')),
			E('td', { 'class': 'td left' }, enable ? _('Enabled') : _('Disabled'))
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('ACS URL')),
			E('td', { 'class': 'td left' }, url || '—')
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('ACS credentials')),
			E('td', { 'class': 'td left' }, acsUser || '—')
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Periodic Inform')),
			E('td', { 'class': 'td left' }, periodic ? (_('Enabled') + ', ' + interval + ' s') : _('Disabled'))
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('WAN interface')),
			E('td', { 'class': 'td left' }, iface + ' / ' + port)
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Device identity')),
			E('td', { 'class': 'td left' }, mfr + ' ' + product + ' / ' + serial)
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Firmware')),
			E('td', { 'class': 'td left' }, sw || '—')
		]),
		E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left' }, _('Remote firmware upgrade')),
			E('td', { 'class': 'td left' }, [
				E('strong', { 'style': 'color:' + (allowFw ? 'orange' : 'green') },
					allowFw ? _('Allowed (ACS may flash firmware)') : _('Disabled (recommended default)')),
				E('div', { 'style': 'font-size:90%;opacity:.8' },
					keepCfg ? _('Upgrade keeps configuration (sysupgrade without -n)') : _('Upgrade wipes configuration (sysupgrade -n)'))
			])
		])
	];

	return E('table', { 'class': 'table' }, rows);
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('tr069'),
			L.resolveDefault(callServiceList('tr069'), {}),
			L.resolveDefault(callTr069Status(), null),
			loadLogText()
		]);
	},

	render: function(data) {
		var svclist = data[1] || {};
		var status = data[2];
		var logText = data[3] || '';
		var runinfo = serviceRunning(svclist);

		var logLines = logText.trim().split(/\n/).filter(function(line) {
			return /tr069|easycwmp/i.test(line);
		});
		if (logLines.length > 200)
			logLines = logLines.slice(logLines.length - 200);

		var logArea = E('textarea', {
			'id': 'tr069-log',
			'style': 'width:100%;font-family:monospace;font-size:12px',
			'readonly': 'readonly',
			'wrap': 'off',
			'rows': Math.min(20, Math.max(4, logLines.length + 1))
		}, [ logLines.join('\n') || _('No TR-069 log entries yet.') ]);

		var statusNode = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('TR-069 Status')),
			renderStatusTable(svclist, status, !!runinfo),
			E('div', { 'style': 'margin-top:1em' }, [
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': ui.createHandlerFn(this, 'handleInform')
				}, _('Inform ACS now')),
				' ',
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': ui.createHandlerFn(this, 'handleRefreshLog')
				}, _('Refresh log')),
				' ',
				E('button', {
					'class': 'cbi-button cbi-button-negative',
					'click': ui.createHandlerFn(this, 'handleReboot')
				}, _('Reboot'))
			])
		]);

		var logSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('TR-069 Log')),
			logArea
		]);

		var m = new form.Map('tr069', _('TR-069 / CWMP Client'),
			_('TR-069 (CWMP) client for remote management via GenieACS or any standard ACS. Disabled by default; configure the ACS URL and enable it to connect.'));

		var s = m.section(form.NamedSection, 'local', 'local', _('Service'));
		s.addremove = false;
		s.tab('general', _('General'));
		s.tab('security', _('Connection Request'));
		s.tab('firmware', _('Firmware Upgrade'));

		var o = s.taboption('general', form.Flag, 'enable', _('Enable TR-069 client'),
			_('Disabled by default. When enabled, the service connects to the configured ACS URL.'));
		o.default = '0';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'interface', _('WAN interface'),
			_('Logical network interface (e.g. wan) or netdev (e.g. eth1) used for the connection request URL and address change detection. "auto" selects the detected WAN.'));
		o.default = 'wan';
		o.placeholder = 'wan';

		o = s.taboption('general', form.Value, 'port', _('Connection request port'),
			_('TCP port for the CWMP connection request HTTP server (default 7547).'));
		o.datatype = 'port';
		o.default = '7547';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'provisioning_code', _('Provisioning code'),
			_('Optional provisioning code reported to the ACS.'));
		o.placeholder = '';

		o = s.taboption('general', form.Value, 'logging_level', _('Log level'),
			_('Verbosity of daemon logging to syslog.'));
		o.value('0', _('Critical'));
		o.value('1', _('Warning'));
		o.value('2', _('Notice'));
		o.value('3', _('Info'));
		o.value('4', _('Debug'));
		o.default = '3';

		o = s.taboption('security', form.Value, 'username', _('Connection request username'),
			_('Username the ACS must use for connection request authentication.'));
		o.default = 'easycwmp';

		o = s.taboption('security', form.Value, 'password', _('Connection request password'));
		o.password = true;
		o.default = 'easycwmp';

		o = s.taboption('security', form.ListValue, 'authentication', _('Connection request authentication'),
			_('HTTP authentication scheme for connection requests.'));
		o.value('Digest', 'Digest');
		o.value('Basic', 'Basic');
		o.default = 'Digest';

		o = s.taboption('firmware', form.Flag, 'allow_firmware_upgrade', _('Allow remote firmware upgrade from ACS'),
			_('SECURITY NOTICE: disabled by default. When enabled, the ACS may send a Download RPC for a firmware image. Images are downloaded over HTTP/HTTPS, size/hash checked (if configured) and strictly validated with sysupgrade -T before flashing. The X2000T backend additionally verifies the container checksum/seal via x2000t-fwupd.'));
		o.default = '0';
		o.rmempty = false;

		o = s.taboption('firmware', form.Flag, 'firmware_keep_config', _('Preserve configuration on firmware upgrade'),
			_('Recommended. Runs sysupgrade without -n so /etc/config and TR-069 state (including pending TransferComplete) survive. Unchecking runs sysupgrade -n and wipes the configuration.'));
		o.default = '1';
		o.rmempty = false;

		o = s.taboption('firmware', form.Value, 'firmware_sha256', _('Expected firmware SHA-256 (optional)'),
			_('If set (64 hex characters), a downloaded firmware image must match this SHA-256 digest or the download is rejected.'));
		o.placeholder = '64 hex characters';
		o.validate = function(section_id, value) {
			if (!value)
				return true;
			return /^[0-9a-fA-F]{64}$/.test(value) ? true : _('Must be 64 hexadecimal characters');
		};

		var s2 = m.section(form.NamedSection, 'acs', 'acs', _('ACS'));
		s2.addremove = false;

		o = s2.option(form.Value, 'url', _('ACS URL'),
			_('HTTP or HTTPS URL of the ACS, e.g. http://acs.example.com:7547/ or https://acs.example.com/'));
		o.placeholder = 'http://acs.example.com:7547/';
		o.validate = function(section_id, value) {
			if (!value)
				return true;
			return /^https?:\/\/\S+$/i.test(value) ? true : _('URL must start with http:// or https://');
		};

		o = s2.option(form.Value, 'username', _('ACS username'));
		o = s2.option(form.Value, 'password', _('ACS password'));
		o.password = true;

		o = s2.option(form.Value, 'parameter_key', _('ParameterKey'),
			_('Optional parameter key reported to the ACS in Inform messages.'));

		o = s2.option(form.Flag, 'periodic_enable', _('Periodic Inform'),
			_('Send a periodic Inform to the ACS.'));
		o.default = '1';
		o.rmempty = false;

		o = s2.option(form.Value, 'periodic_interval', _('Periodic Inform interval (seconds)'),
			_('Seconds between periodic informs.'));
		o.datatype = 'uinteger';
		o.default = '300';
		o.rmempty = false;

		o = s2.option(form.Value, 'periodic_time', _('Periodic Inform time'),
			_('Optional UTC reference time for periodic informs (e.g. 2026-01-01T00:00:00Z). Leave empty to use the interval from service start.'));
		o.placeholder = '2026-01-01T00:00:00Z';

		o = s2.option(form.Flag, 'ssl_verify', _('Verify ACS TLS certificate'),
			_('Verify the HTTPS certificate and hostname of the ACS. Keep enabled unless using a test ACS with a self-signed certificate.'));
		o.default = '1';
		o.rmempty = false;

		o = s2.option(form.Value, 'ssl_cacert', _('CA certificate bundle'),
			_('Path to the CA certificate bundle used for HTTPS ACS connections.'));
		o.default = '/etc/ssl/certs/ca-certificates.crt';
		o.placeholder = '/etc/ssl/certs/ca-certificates.crt';

		return Promise.resolve(m.render()).then(function(formEl) {
			return E('div', {}, [
				statusNode,
				formEl,
				logSection
			]);
		});
	},

	handleInform: function(ev) {
		ev.preventDefault();
		return callTr069Inform('connection_request').then(function() {
			ui.addNotification(null, E('p', {}, _('Connection request triggered; the device will contact the ACS shortly.')), 'info');
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, _('Unable to trigger Inform') + ': ' + (err && err.message ? err.message : _('TR-069 service is not running'))), 'danger');
		});
	},

	handleRefreshLog: function(ev) {
		ev.preventDefault();
		return loadLogText().then(function(logText) {
			var lines = logText.trim().split(/\n/).filter(function(line) {
				return /tr069|easycwmp/i.test(line);
			});
			if (lines.length > 200)
				lines = lines.slice(lines.length - 200);
			var area = document.getElementById('tr069-log');
			if (area) {
				area.value = lines.join('\n') || _('No TR-069 log entries yet.');
				area.rows = Math.min(20, Math.max(4, lines.length + 1));
			}
			ui.addNotification(null, E('p', {}, _('Log refreshed')), 'info');
		});
	},

	handleReboot: function(ev) {
		ev.preventDefault();
		ui.showModal(_('Reboot'), [
			E('p', {}, _('Reboot the router now? Active connections will be interrupted.')),
			E('div', { 'class': 'right' }, [
				E('button', { 'class': 'btn', 'click': ui.hideModal }, _('Cancel')),
				' ',
				E('button', {
					'class': 'btn cbi-button-negative',
					'click': ui.createHandlerFn(this, function() {
						return callReboot().then(function(res) {
							if (res != 0)
								throw new Error(_('The reboot command failed with code') + ' ' + res);
							ui.hideModal();
							ui.showModal(_('Rebooting…'), [
								E('p', { 'class': 'spinning' }, _('Waiting for device...'))
							]);
							ui.awaitReconnect();
						}).catch(function(err) {
							ui.addNotification(null, E('p', {}, err.message), 'danger');
						});
					})
				}, _('Reboot'))
			])
		]);
	}
});
