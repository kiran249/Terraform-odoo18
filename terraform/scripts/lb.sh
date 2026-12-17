# ---- lb.sh: UAT-LB-01 -- HAProxy load balancer ---------------------------
#   public  :80, :443        -> every worker :80/:443 (NGINX Ingress Controller)
#   private :<NodePorts>     -> every worker, same port (apps' NodePorts, VPN use)
#   private :6443            -> every control-plane server :6443 (Kubernetes API)
#   private :8404/stats      -> HAProxy status page
# TLS (HTTPS) is not decrypted here: it passes through to the Ingress Controller,
# which holds the certificate (main README, "HTTPS with your own certificate").

log "Installing HAProxy"
apt_get install -y haproxy

servers() {   # servers <port> <ips...>
    local port="$1" i=1 ip; shift
    for ip in "$@"; do
        printf '    server node%02d %s:%s check inter 5s fall 3 rise 2\n' "${i}" "${ip}" "${port}"
        i=$((i + 1))
    done
}

{
cat <<CFG
# Generated on first boot by terraform/scripts/lb.sh
global
    log /dev/log local0
    maxconn 20000
    daemon

defaults
    mode tcp
    log global
    option tcplog
    option dontlognull
    timeout connect 5s
    # Long timeouts: Odoo keeps websockets open; database restores upload slowly.
    timeout client 1h
    timeout server 1h

frontend web_http
    bind :80
    default_backend ingress_http

backend ingress_http
    balance roundrobin
$(servers 80 ${WORKER_IPS})

frontend web_https
    bind :443
    default_backend ingress_https

backend ingress_https
    balance roundrobin
$(servers 443 ${WORKER_IPS})

frontend kube_api
    bind ${PRIVATE_IP}:6443
    default_backend kube_api

backend kube_api
    balance roundrobin
    option tcp-check
$(servers 6443 ${CONTROL_PLANE_IPS})

frontend stats
    mode http
    bind ${PRIVATE_IP}:8404
    stats enable
    stats uri /stats
    stats refresh 10s
CFG
for port in ${NODE_PORTS}; do
cat <<CFG

frontend nodeport_${port}
    bind ${PRIVATE_IP}:${port}
    default_backend nodeport_${port}

backend nodeport_${port}
    balance roundrobin
$(servers "${port}" ${WORKER_IPS})
CFG
done
} > /etc/haproxy/haproxy.cfg

haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable haproxy
systemctl restart haproxy

log "Load balancer ready. Status page (over the VPN): http://${PRIVATE_IP}:8404/stats"
touch /root/SETUP_DONE
