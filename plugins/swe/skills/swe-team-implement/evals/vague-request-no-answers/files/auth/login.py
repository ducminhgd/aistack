USERS = {"demo": "demo-password"}


def login(username, password, client_ip):
    return USERS.get(username) == password
