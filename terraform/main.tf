data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(
    data.aws_availability_zones.available.names,
    0,
    2
  )

  public_subnets = {
    public-a = {
      cidr = "10.0.1.0/24"
      az   = local.azs[0]
    }

    public-b = {
      cidr = "10.0.2.0/24"
      az   = local.azs[1]
    }
  }

  public_subnet_ids = [
    for subnet in aws_subnet.public : subnet.id
  ]

  common_tags = {
    Project     = "slo-gitops-platform"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

# -----------------------------------
# VPC
# -----------------------------------

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-vpc"
  })
}

# -----------------------------------
# Internet Gateway
# -----------------------------------

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-igw"
  })
}

# -----------------------------------
# Public Subnets
# -----------------------------------

resource "aws_subnet" "public" {
  for_each = local.public_subnets

  vpc_id                  = aws_vpc.main.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = true

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-${each.key}"

    "kubernetes.io/role/elb" = "1"

    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  })
}

# -----------------------------------
# Public Route Table
# -----------------------------------

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-public-rt"
  })
}

resource "aws_route" "internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# -----------------------------------
# EKS Cluster
# -----------------------------------

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id     = aws_vpc.main.id
  subnet_ids = local.public_subnet_ids

  # API endpoint access
  endpoint_private_access = true
  endpoint_public_access  = true

  endpoint_public_access_cidrs = [
    var.admin_cidr
  ]

  enable_cluster_creator_admin_permissions = true

  # Required Kubernetes add-ons
  addons = {
    vpc-cni = {
      before_compute = true
    }

    kube-proxy = {}

    coredns = {}
  }

  # Initial worker node group
  eks_managed_node_groups = {
    initial = {
      name = "${var.cluster_name}-workers"

      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = ["t3.medium"]
      capacity_type  = "ON_DEMAND"

      min_size     = 2
      max_size     = 2
      desired_size = 2

      # Worker nodes only in the first AZ
      subnet_ids = [
        aws_subnet.public["public-a"].id
      ]
      # subnet_ids = local.public_subnet_ids

      labels = {
        workload = "general"
      }
    }
  }

  tags = local.common_tags
}

# -----------------------------------
# ECR Repository
# -----------------------------------

resource "aws_ecr_repository" "order_service" {
  name                 = "order-service"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = local.common_tags
}

# Retain only the latest 10 images
resource "aws_ecr_lifecycle_policy" "order_service" {
  repository = aws_ecr_repository.order_service.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep latest 10 images"

      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }

      action = {
        type = "expire"
      }
    }]
  })
}

resource "aws_iam_role" "eks_console_admin" {
  name = "EKSConsoleAdmin"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Principal = {
        AWS = "arn:aws:iam::666278775339:root"
      }

      Action = "sts:AssumeRole"

      Condition = {
        ArnEquals = {
          "aws:PrincipalArn" = "arn:aws:iam::666278775339:root"
        }
      }
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "eks_console_access" {
  name = "EKSConsoleAccess"
  role = aws_iam_role.eks_console_admin.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Action = [
        "eks:DescribeCluster",
        "eks:ListClusters",
        "eks:ListNodegroups",
        "eks:DescribeNodegroup",
        "eks:ListUpdates",
        "eks:DescribeUpdate",
        "eks:AccessKubernetesApi"
      ]

      Resource = "*"
    }]
  })
}

resource "aws_eks_access_entry" "console_admin" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_iam_role.eks_console_admin.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "console_admin" {
  cluster_name  = module.eks.cluster_name
  principal_arn = aws_iam_role.eks_console_admin.arn

  policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [
    aws_eks_access_entry.console_admin
  ]
}