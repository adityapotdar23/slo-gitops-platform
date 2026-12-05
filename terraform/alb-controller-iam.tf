
locals {
  alb_controller_oidc_issuer = "https://oidc.eks.ap-south-1.amazonaws.com/id/69462EE6260239D9686AE07D3CD3C98D"

  alb_controller_oidc_hostpath = replace(
    local.alb_controller_oidc_issuer,
    "https://",
    ""
  )

  alb_controller_oidc_provider_arn = "arn:aws:iam::666278775339:oidc-provider/${local.alb_controller_oidc_hostpath}"
}

# Permissions required by AWS Load Balancer Controller
resource "aws_iam_policy" "alb_controller" {
  name        = "AWSLoadBalancerControllerIAMPolicy"
  description = "IAM permissions for AWS Load Balancer Controller"

  policy = file("${path.module}/iam_policy.json")
}

# Allow only the controller's Kubernetes service account to assume this role
resource "aws_iam_role" "alb_controller" {
  name = "AmazonEKSLoadBalancerControllerRole"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = local.alb_controller_oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.alb_controller_oidc_hostpath}:aud" = "sts.amazonaws.com"
            "${local.alb_controller_oidc_hostpath}:sub" = "system:serviceaccount:kube-system:aws-load-balancer-controller"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "alb_controller" {
  role       = aws_iam_role.alb_controller.name
  policy_arn = aws_iam_policy.alb_controller.arn
}

output "alb_controller_role_arn" {
  description = "IAM role ARN for AWS Load Balancer Controller"
  value       = aws_iam_role.alb_controller.arn
}