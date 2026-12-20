// SPDX-License-Identifier: GPL-2.0
/* Módulo vacío de la prueba de instalación de Pulso Linux (fase 0). */
#include <linux/module.h>

static int __init pulso_prueba_init(void)
{
	return 0;
}

static void __exit pulso_prueba_exit(void)
{
}

module_init(pulso_prueba_init);
module_exit(pulso_prueba_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Prueba de DKMS de Pulso Linux");
