# == Class: bitbucket::config
#
# This configures the bitbucket module
#
# @param version
#   Bitbucket version
# @param user
#   Service user
# @param group
#   Service group
# @param proxy
#   Proxy configuration hash
# @param context_path
#   Context path for web interface
# @param tomcat_port
#   Port for web interface
# @param config_properties
#   Additional configuration properties
#
class bitbucket::config (
  String $version                        = $bitbucket::version,
  String $user                          = $bitbucket::user,
  String $group                         = $bitbucket::group,
  Optional[Hash] $proxy                 = $bitbucket::proxy,
  Optional[String] $context_path        = $bitbucket::context_path,
  Integer $tomcat_port                  = $bitbucket::tomcat_port,
  Optional[Hash] $config_properties     = $bitbucket::config_properties,
) {
  # Bitbucket 10.x secures jdbc.password at startup: it replaces the value in
  # bitbucket.properties with {ATL_SECURED}, moves the secret to its own
  # storage and sets the file to 0600. Rewriting the file with the plain
  # template on every run would restart Bitbucket every run and put the
  # password back on disk, so on 10.x Puppet only creates the file and then
  # leaves it to Bitbucket. Later changes to these settings on an existing
  # host must be made in the file by hand.
  if versioncmp($version, '10.0') >= 0 {
    $properties_replace = false
    $properties_mode    = '0600'
  } else {
    $properties_replace = true
    $properties_mode    = '0640'
  }

  # Atlassian changed where files are installed from ver 3.2.0
  # See issue #16 for more detail
  if versioncmp($version, '3.2.0') > 0 {
    $moved = 'shared/'
    $shared_dir = "${bitbucket::homedir}/${moved}"
    # Shared directory may be already defined when installing DataCenter instances (NFS mounted)
    if ! defined(File[$shared_dir]) {
      file { $shared_dir:
        ensure  => 'directory',
        owner   => $user,
        group   => $group,
        require => File[$bitbucket::homedir],
      }
    }
  } else {
    $moved = undef
  }

  File {
    owner => $bitbucket::user,
    group => $bitbucket::group,
  }

  if versioncmp($version, '3.8.0') >= 0 {
    $server_xml = "${bitbucket::homedir}/shared/server.xml"
  } else {
    $server_xml = "${bitbucket::webappdir}/conf/server.xml"
  }

  if versioncmp($version, '5.0.0') >= 0 {
    $bitbucket_http_port_ensure = 'absent'
    $bitbucket_server_xml_ensure = 'absent'
    $bitbucket_user_script = 'set-bitbucket-user'
    $bitbucket_startup_script = '_start-webapp'
  } else {
    $bitbucket_http_port_ensure = 'present'
    $bitbucket_server_xml_ensure = 'present'
    $bitbucket_user_script = 'user'
    $bitbucket_startup_script = 'setenv'
  }

  file { "${bitbucket::webappdir}/bin/${bitbucket_startup_script}.sh":
    content => template("bitbucket/${bitbucket_startup_script}.sh.erb"),
    mode    => '0750',
    require => Class['bitbucket::install'],
    notify  => Class['bitbucket::service'],
  }

  -> file { "${bitbucket::webappdir}/bin/${bitbucket_user_script}.sh":
    content => template("bitbucket/${bitbucket_user_script}.sh.erb"),
    mode    => '0750',
    require => [
      Class['bitbucket::install'],
      File[$bitbucket::webappdir],
      File[$bitbucket::homedir]
    ],
  }

  -> file { $server_xml:
    ensure  => $bitbucket_server_xml_ensure,
    content => template('bitbucket/server.xml.erb'),
    mode    => '0640',
    require => Class['bitbucket::install'],
    notify  => Class['bitbucket::service'],
  }

  -> ini_setting { 'bitbucket_httpport':
    ensure  => $bitbucket_http_port_ensure,
    path    => "${bitbucket::webappdir}/conf/scripts.cfg",
    section => '',
    setting => 'bitbucket_httpport',
    value   => $tomcat_port,
    require => Class['bitbucket::install'],
    before  => Class['bitbucket::service'],
  }

  -> file { "${bitbucket::homedir}/${moved}bitbucket.properties":
    content   => template('bitbucket/bitbucket.properties.erb'),
    replace   => $properties_replace,
    mode      => $properties_mode,
    # Holds jdbc.password and other secrets; keep them out of logs and reports.
    show_diff => false,
    require   => [
      Class['bitbucket::install'],
      File[$bitbucket::webappdir],
      File[$bitbucket::homedir]
    ],
  }

  # Atlassian removed bundled local search from the install archive starting
  # with Bitbucket 10.x. Data Center now requires an externally-provisioned
  # remote OpenSearch server; there is no local opensearch/ directory in the
  # 10.x tarball for us to manage a config file inside of.
  # See: https://confluence.atlassian.com/bitbucketserver/install-and-configure-a-remote-opensearch-server
  # and: https://confluence.atlassian.com/bitbucketserver/migrate-from-bundled-search-to-remote-opensearch
  #
  # Until remote OpenSearch is provisioned and this module is extended to
  # manage the remote-search connection settings (bitbucket.properties), run
  # 10.x nodes with bitbucket::service_options => '--no-search' in hiera.
  if versioncmp($version, '10.0') >= 0 {
    # No local search config file exists to manage on 10.x+.
  } elsif versioncmp($version, '7.21') >= 0 {
    $search_config = "${bitbucket::webappdir}/opensearch/config/opensearch.yml"
    $search_config_template = 'bitbucket/opensearch.yml.erb'
    file { $search_config:
      content => template($search_config_template),
      mode    => '0640',
      require => [
        Class['bitbucket::install'],
        File[$bitbucket::webappdir],
      ],
    }
  } else {
    $search_config = "${bitbucket::webappdir}/elasticsearch/config-template/elasticsearch.yml"
    $search_config_template = 'bitbucket/elasticsearch.yml.erb'
    file { $search_config:
      content => template($search_config_template),
      mode    => '0640',
      require => [
        Class['bitbucket::install'],
        File[$bitbucket::webappdir],
      ],
    }
  }

  file { "${bitbucket::webappdir}/app/WEB-INF/classes/logback.xml":
    content => template('bitbucket/logback.xml.erb'),
    mode    => '0640',
    require => [
      Class['bitbucket::install'],
      File[$bitbucket::webappdir]
    ],
  }
}
