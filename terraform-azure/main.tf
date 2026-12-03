resource "azurerm_resource_group" "taskflow" {
  name     = "${var.name_prefix}-rg"
  location = var.location
}

resource "azurerm_virtual_network" "taskflow" {
  name                = "${var.name_prefix}-vnet"
  resource_group_name = azurerm_resource_group.taskflow.name
  location            = azurerm_resource_group.taskflow.location
  address_space       = ["10.42.0.0/16"]
}

resource "azurerm_subnet" "app" {
  name                 = "${var.name_prefix}-app"
  resource_group_name  = azurerm_resource_group.taskflow.name
  virtual_network_name = azurerm_virtual_network.taskflow.name
  address_prefixes     = ["10.42.1.0/24"]
}

resource "azurerm_network_security_group" "app" {
  name                = "${var.name_prefix}-nsg"
  resource_group_name = azurerm_resource_group.taskflow.name
  location            = azurerm_resource_group.taskflow.location

  security_rule {
    name                       = "AllowAdminSsh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefixes    = var.admin_source_cidrs
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "AllowWebProxy"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = ["80", "443"]
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "DenyOtherSsh"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_public_ip" "app" {
  name                = "${var.name_prefix}-ip"
  resource_group_name = azurerm_resource_group.taskflow.name
  location            = azurerm_resource_group.taskflow.location
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "app" {
  name                = "${var.name_prefix}-nic"
  resource_group_name = azurerm_resource_group.taskflow.name
  location            = azurerm_resource_group.taskflow.location

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.app.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.app.id
  }
}

resource "azurerm_network_interface_security_group_association" "app" {
  network_interface_id      = azurerm_network_interface.app.id
  network_security_group_id = azurerm_network_security_group.app.id
}

resource "azurerm_linux_virtual_machine" "app" {
  name                            = "${var.name_prefix}-vm"
  resource_group_name             = azurerm_resource_group.taskflow.name
  location                        = azurerm_resource_group.taskflow.location
  size                            = var.vm_size
  network_interface_ids           = [azurerm_network_interface.app.id]
  admin_username                  = var.admin_username
  disable_password_authentication = true
  custom_data                     = filebase64("${path.module}/cloud-init.yaml")

  admin_ssh_key {
    username   = var.admin_username
    public_key = trimspace(file(pathexpand(var.ssh_public_key_path)))
  }

  os_disk {
    name                 = "${var.name_prefix}-os"
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  depends_on = [azurerm_network_interface_security_group_association.app]
}

resource "azurerm_managed_disk" "postgres" {
  name                 = "${var.name_prefix}-postgres"
  resource_group_name  = azurerm_resource_group.taskflow.name
  location             = azurerm_resource_group.taskflow.location
  storage_account_type = "StandardSSD_LRS"
  create_option        = "Empty"
  disk_size_gb         = var.data_disk_size_gb
}

resource "azurerm_virtual_machine_data_disk_attachment" "postgres" {
  managed_disk_id    = azurerm_managed_disk.postgres.id
  virtual_machine_id = azurerm_linux_virtual_machine.app.id
  lun                = 0
  caching            = "None"
}
